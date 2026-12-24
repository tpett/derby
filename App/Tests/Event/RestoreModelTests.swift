import DerbyEngine
import DerbyStore
import SQLite3
import XCTest

@testable import DerbyApp

private final class MemoryStorage: RecentEventsStoring, @unchecked Sendable {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

@MainActor
final class RestoreModelTests: XCTestCase {
    private var root: URL!
    private var destination: BackupDestination!
    private let hour: Int64 = 3_600_000_000

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-restore-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        destination = BackupDestination(folder: root.appending(path: "Backups", directoryHint: .isDirectory))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeSession(
        worker: (@Sendable (BackupSnapshot, URL) throws -> Void)? = nil
    ) -> EventSession {
        EventSession(
            recents: RecentEvents(storage: MemoryStorage()), home: root,
            restoreWorker: worker ?? { try $0.restore(to: $1) })
    }

    private func makeModel(
        _ session: EventSession, destination: BackupDestination?? = .none, parent: URL? = nil
    ) -> RestoreModel {
        RestoreModel(
            session: session, destination: destination ?? self.destination,
            parent: parent ?? root.appending(path: "Events", directoryHint: .isDirectory),
            timeZone: TimeZone(identifier: "UTC")!)
    }

    @discardableResult
    private func backUp(
        title: String, at micros: Int64, photo: String? = nil, into target: BackupDestination? = nil
    ) throws -> BackupSnapshot {
        let folder = root.appending(path: "live-\(micros).derby")
        let store = try EventStore.create(at: folder)
        defer { try? store.close() }
        try RaceEngine(store: store).setTitle(title)
        if let photo {
            try Data("jpeg".utf8).write(to: store.photosFolder.appending(path: photo))
            try store.database.write { db in
                try db.execute(
                    sql:
                        "INSERT INTO entry (racer_name, car_name, car_number, class, body_type) VALUES ('R', 'C', 1, 'open', 'wood')"
                )
                try db.execute(
                    sql: "INSERT INTO photo (entry_id, original_file) VALUES (?, ?)",
                    arguments: [db.lastInsertedRowID, photo])
            }
        }
        return try store.backup(to: target ?? destination, at: Timestamp(microsecondsSinceEpoch: micros)).snapshot
    }

    private func markNewerSchema(_ snapshot: BackupSnapshot) {
        var db: OpaquePointer?
        sqlite3_open(snapshot.folder.appending(path: "event.sqlite").path, &db)
        sqlite3_exec(db, "INSERT INTO grdb_migrations (identifier) VALUES ('v999')", nil, nil, nil)
        sqlite3_close(db)
    }

    func testRowsListNewestFirstWithTitleTimeAndSize() async throws {
        try backUp(title: "Spring Derby", at: 3 * hour)
        try backUp(title: "Fall Derby", at: 5 * hour)
        let model = makeModel(makeSession())
        await model.load()
        XCTAssertEqual(model.rows.map(\.title), ["Fall Derby", "Spring Derby"])
        XCTAssertEqual(model.rows.map(\.timeText), ["1970-01-01 05:00", "1970-01-01 03:00"])
        XCTAssertTrue(model.rows.allSatisfy { !$0.sizeText.isEmpty && $0.problem == nil })
    }

    func testSizeTextUsesFileUnits() {
        XCTAssertEqual(RestoreModel.sizeText(2_000), "2 KB")
    }

    func testRowsThatCannotBeRestoredExplainWhy() async throws {
        let newer = try backUp(title: "Newer", at: hour)
        markNewerSchema(newer)
        let photo = try backUp(title: "Photos", at: 2 * hour, photo: "car.jpg")
        _ = photo
        try FileManager.default.removeItem(at: destination.photosFolder.appending(path: "car.jpg"))
        let model = makeModel(makeSession())
        await model.load()
        let problems = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.title, $0.problem) })
        XCTAssertTrue(problems["Newer"]??.contains("newer version") ?? false)
        XCTAssertTrue(problems["Photos"]??.contains("car.jpg") ?? false)
    }

    func testDefaultNameIsTheSanitisedTitleWithRestored() async throws {
        let snapshot = try backUp(title: "Fall/Derby: 2026", at: hour)
        let model = makeModel(makeSession())
        await model.load()
        model.select(model.rows[0].id)
        XCTAssertEqual(model.name, "Fall-Derby- 2026 (restored)")
        XCTAssertEqual(model.targetURL?.lastPathComponent, "Fall-Derby- 2026 (restored).derby")
        _ = snapshot
    }

    func testDefaultNameForAnUntitledEventStillRestores() async throws {
        let snapshot = try backUp(title: "x", at: hour)
        var db: OpaquePointer?
        sqlite3_open(snapshot.folder.appending(path: "event.sqlite").path, &db)
        sqlite3_exec(db, "UPDATE event SET title = ''", nil, nil, nil)
        sqlite3_close(db)
        let model = makeModel(makeSession())
        await model.load()
        model.select(model.rows[0].id)
        XCTAssertEqual(model.name, "Event (restored)")
    }

    func testDefaultNameSkipsAFolderThatAlreadyExists() async throws {
        try backUp(title: "Spring", at: hour)
        let parent = root.appending(path: "Events", directoryHint: .isDirectory)
        for name in ["Spring (restored).derby", "Spring (restored 2).derby"] {
            try FileManager.default.createDirectory(
                at: parent.appending(path: name), withIntermediateDirectories: true)
        }
        let model = makeModel(makeSession(), parent: parent)
        await model.load()
        model.select(model.rows[0].id)
        XCTAssertEqual(model.name, "Spring (restored 3)")
    }

    func testRestoreIsDisabledWithAReasonUntilARestorableBackupAndFreeNameAreChosen() async throws {
        try backUp(title: "Spring", at: hour)
        let newer = try backUp(title: "Newer", at: 2 * hour)
        markNewerSchema(newer)
        let parent = root.appending(path: "Events", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: parent.appending(path: "Taken.derby"), withIntermediateDirectories: true)
        let model = makeModel(makeSession(), parent: parent)
        await model.load()
        XCTAssertEqual(model.disabledReason, "Choose a backup to restore.")
        model.select(model.rows[0].id)
        XCTAssertTrue(model.disabledReason?.contains("newer version") ?? false)
        model.select(model.rows[1].id)
        XCTAssertNil(model.disabledReason)
        model.name = "Taken"
        XCTAssertEqual(model.disabledReason, "Taken.derby already exists. Choose another name.")
        model.name = "  "
        XCTAssertEqual(model.disabledReason, "Enter a name for the restored event.")
        XCTAssertFalse(model.canRestore)
    }

    func testRestoreBuildsANewFolderOpensItAndLeavesTheBackupUntouched() async throws {
        let snapshot = try backUp(title: "Spring Derby", at: hour, photo: "car.jpg")
        let before = try Data(contentsOf: snapshot.folder.appending(path: "event.sqlite"))
        let session = makeSession()
        let model = makeModel(session)
        await model.load()
        model.select(model.rows[0].id)
        let restored = await model.restore()
        XCTAssertTrue(restored)
        XCTAssertNil(model.error)
        let target = root.appending(path: "Events/Spring Derby (restored).derby")
        XCTAssertEqual(session.engine?.store.folder.standardizedFileURL, target.standardizedFileURL)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Spring Derby")
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appending(path: "photos/car.jpg").path))
        XCTAssertEqual(try Data(contentsOf: snapshot.folder.appending(path: "event.sqlite")), before)
        XCTAssertEqual(try destination.snapshots().count, 1)
    }

    func testRestoreReplacesTheOpenEvent() async throws {
        try backUp(title: "Backed Up", at: hour)
        let session = makeSession()
        let other = root.appending(path: "Other.derby")
        let store = try EventStore.create(at: other)
        try RaceEngine(store: store).setTitle("Other")
        try store.close()
        XCTAssertTrue(session.attemptOpen(other))
        let model = makeModel(session)
        await model.load()
        model.select(model.rows[0].id)
        let restored = await model.restore()
        XCTAssertTrue(restored)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Backed Up")
    }

    func testRestoringIntoASyncedFolderNeedsConsentAndCreatesNothingWithoutIt() async throws {
        let snapshot = try backUp(title: "Spring", at: hour)
        let documents = root.appending(path: "Documents", directoryHint: .isDirectory)
        let session = makeSession()
        let model = makeModel(session, parent: documents)
        await model.load()
        model.select(model.rows[0].id)
        XCTAssertEqual(model.warning?.location, .documents)
        XCTAssertEqual(model.disabledReason, "Confirm the location warning to continue.")
        let declined = await model.restore()
        XCTAssertFalse(declined)
        XCTAssertFalse(FileManager.default.fileExists(atPath: documents.path))

        let target = documents.appending(path: "Spring (restored).derby")
        do {
            try await session.restore(snapshot, to: target, allowSyncedLocation: false)
            XCTFail("expected the unconfirmed location to be refused")
        } catch {
            XCTAssertEqual(error as? EventSessionError, .syncedLocationNotConfirmed)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: documents.path))
        XCTAssertNil(session.engine)

        model.acknowledgedWarning = true
        XCTAssertNil(model.disabledReason)
        let restored = await model.restore()
        XCTAssertTrue(restored)
        XCTAssertNil(session.pendingOpen)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Spring")
    }

    func testChoosingAnotherLocationWithdrawsTheConsent() async throws {
        try backUp(title: "Spring", at: hour)
        let documents = root.appending(path: "Documents", directoryHint: .isDirectory)
        let model = makeModel(makeSession(), parent: documents)
        await model.load()
        model.select(model.rows[0].id)
        model.acknowledgedWarning = true
        model.chooseParent(root.appending(path: "Desktop", directoryHint: .isDirectory))
        XCTAssertFalse(model.acknowledgedWarning)
        XCTAssertEqual(model.warning?.location, .desktop)
    }

    func testATargetInsideTheBackupFolderIsRefusedWithAReason() async throws {
        try backUp(title: "Spring", at: hour)
        let model = makeModel(makeSession(), parent: destination.folder)
        await model.load()
        model.select(model.rows[0].id)
        XCTAssertTrue(model.disabledReason?.contains("inside the backup folder") ?? false)
        let restored = await model.restore()
        XCTAssertFalse(restored)
    }

    func testCancellingDuringTheCopyPublishesNothingAndKeepsTheOpenEvent() async throws {
        try backUp(title: "Spring", at: hour)
        let started = expectation(description: "worker started")
        let gate = DispatchSemaphore(value: 0)
        let session = makeSession(worker: { snapshot, target in
            started.fulfill()
            gate.wait()
            try Task.checkCancellation()
            try snapshot.restore(to: target)
        })
        let other = root.appending(path: "Other.derby")
        let store = try EventStore.create(at: other)
        try RaceEngine(store: store).setTitle("Other")
        try store.close()
        XCTAssertTrue(session.attemptOpen(other))
        let model = makeModel(session)
        await model.load()
        model.select(model.rows[0].id)
        let running = Task { await model.restore() }
        await fulfillment(of: [started], timeout: 10)
        XCTAssertEqual(model.phase, .restoring)
        XCTAssertEqual(model.disabledReason, "Restoring…")
        let cancelling = Task { await model.cancel() }
        await Task.yield()
        gate.signal()
        await cancelling.value
        let restored = await running.value
        XCTAssertFalse(restored)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Other")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: root.appending(path: "Events/Spring (restored).derby").path))
    }

    func testALoadThatFinishesAfterANewerOneCannotOverwriteIt() async throws {
        let slowFolder = root.appending(path: "Slow", directoryHint: .isDirectory)
        let fastFolder = root.appending(path: "Fast", directoryHint: .isDirectory)
        try backUp(title: "Slow", at: hour, into: BackupDestination(folder: slowFolder))
        try backUp(title: "Fast", at: 2 * hour, into: BackupDestination(folder: fastFolder))
        let slowStarted = expectation(description: "slow list started")
        let release = DispatchSemaphore(value: 0)
        let model = RestoreModel(
            session: makeSession(), destination: nil, parent: root, timeZone: TimeZone(identifier: "UTC")!,
            lister: { destination in
                if destination.folder == slowFolder {
                    slowStarted.fulfill()
                    release.wait()
                }
                return try destination.summaries()
            })
        let first = Task { await model.use(folder: slowFolder) }
        await fulfillment(of: [slowStarted], timeout: 10)
        await model.use(folder: fastFolder)
        release.signal()
        await first.value
        XCTAssertEqual(model.rows.map(\.title), ["Fast"])
        XCTAssertEqual(model.destination?.folder, fastFolder)
        XCTAssertEqual(model.phase, .loaded)
    }

    func testAFailedRestoreReportsRemediationAndKeepsTheOpenEvent() async throws {
        try backUp(title: "Spring", at: hour)
        let session = makeSession(worker: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
        let other = root.appending(path: "Other.derby")
        let store = try EventStore.create(at: other)
        try RaceEngine(store: store).setTitle("Other")
        try store.close()
        XCTAssertTrue(session.attemptOpen(other))
        let model = makeModel(session)
        await model.load()
        model.select(model.rows[0].id)
        let restored = await model.restore()
        XCTAssertFalse(restored)
        XCTAssertTrue(model.error?.summary.contains("full") ?? false)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Other")
        XCTAssertNil(model.disabledReason)
    }

    func testARestoreWhoseAssetVanishedAfterListingCreatesNothing() async throws {
        try backUp(title: "Spring", at: hour, photo: "car.jpg")
        let session = makeSession()
        let model = makeModel(session)
        await model.load()
        model.select(model.rows[0].id)
        try FileManager.default.removeItem(at: destination.photosFolder.appending(path: "car.jpg"))
        let restored = await model.restore()
        XCTAssertFalse(restored)
        XCTAssertTrue(model.error?.summary.contains("car.jpg") ?? false)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: root.appending(path: "Events/Spring (restored).derby").path))
    }

    func testAMissingBackupFolderIsReportedNotListedAsEmpty() async throws {
        let model = makeModel(makeSession())
        await model.load()
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertTrue(model.error?.summary.contains("missing") ?? false)
    }

    func testAnEmptyBackupFolderSaysNoBackupsWereFound() async throws {
        try FileManager.default.createDirectory(at: destination.folder, withIntermediateDirectories: true)
        let model = makeModel(makeSession())
        await model.load()
        XCTAssertNil(model.error)
        XCTAssertTrue(model.emptyMessage?.contains("No backups") ?? false)
    }

    func testWithoutAConfiguredFolderTheOperatorIsAskedToChooseOne() async {
        let model = makeModel(makeSession(), destination: .some(nil))
        await model.load()
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.emptyMessage, "No backup folder is set. Choose the folder your backups are in.")
    }

    func testChoosingAFolderListsItsBackups() async throws {
        try backUp(title: "Spring", at: hour)
        let model = makeModel(makeSession(), destination: .some(nil))
        await model.load()
        await model.use(folder: destination.folder)
        XCTAssertEqual(model.rows.map(\.title), ["Spring"])
        XCTAssertEqual(model.destination, destination)
    }

    func testChoosingAnotherFolderClearsTheSelection() async throws {
        try backUp(title: "Spring", at: hour)
        let model = makeModel(makeSession())
        await model.load()
        model.select(model.rows[0].id)
        await model.use(folder: root.appending(path: "Elsewhere", directoryHint: .isDirectory))
        XCTAssertNil(model.selection)
        XCTAssertTrue(model.rows.isEmpty)
    }
}

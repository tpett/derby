import DerbyEngine
import DerbyStore
import SQLite3
import XCTest

@testable import DerbyApp

private final class MemoryStorage: RecentEventsStoring, @unchecked Sendable {
    var paths: [String] = []
    func load() -> [String] { paths }
    func save(_ paths: [String]) { self.paths = paths }
}

@MainActor
final class EventSessionTests: XCTestCase {
    private var root: URL!
    private var storage: MemoryStorage!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-session-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        storage = MemoryStorage()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeSession() -> EventSession {
        EventSession(recents: RecentEvents(storage: storage), home: root)
    }

    private func makeEvent(at folder: URL, title: String = "Seed") throws {
        let store = try EventStore.create(at: folder)
        try RaceEngine(store: store).setTitle(title)
        try store.close()
    }

    private func markAsNewerSchema(_ folder: URL) {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(folder.appending(path: "event.sqlite").path, &db), SQLITE_OK)
        XCTAssertEqual(
            sqlite3_exec(db, "INSERT INTO grdb_migrations (identifier) VALUES ('v999')", nil, nil, nil),
            SQLITE_OK)
        sqlite3_close(db)
    }

    func testOpeningASyncedFolderWaitsForConfirmation() throws {
        let documents = root.appending(path: "Documents", directoryHint: .isDirectory)
        let folder = documents.appending(path: "Synced.derby")
        try makeEvent(at: folder)
        let session = makeSession()
        session.requestOpen(folder)
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.pendingOpen?.folder, folder)
        XCTAssertEqual(session.pendingOpen?.warning.location, .documents)
    }

    func testConfirmingThePendingOpenOpensTheEvent() throws {
        let folder = root.appending(path: "Desktop/Synced.derby")
        try makeEvent(at: folder, title: "Synced")
        let session = makeSession()
        session.requestOpen(folder)
        session.confirmPendingOpen()
        XCTAssertEqual(session.engine?.snapshot.event.title, "Synced")
        XCTAssertNil(session.pendingOpen)
    }

    func testCancellingThePendingOpenLeavesTheCurrentEventAlone() throws {
        let folder = root.appending(path: "Documents/Synced.derby")
        try makeEvent(at: folder)
        let session = makeSession()
        try session.create(CreateEventForm(title: "Current", parent: root, home: root))
        let current = session.engine
        session.requestOpen(folder)
        session.cancelPendingOpen()
        XCTAssertNil(session.pendingOpen)
        XCTAssertTrue(session.engine === current)
    }

    func testOpeningAnUnsyncedFolderNeedsNoConfirmation() throws {
        let folder = root.appending(path: "Local.derby")
        try makeEvent(at: folder, title: "Local")
        let session = makeSession()
        session.requestOpen(folder)
        XCTAssertNil(session.pendingOpen)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Local")
    }

    func testEventFromANewerVersionIsRefusedAndTheOpenEventSurvives() throws {
        let newer = root.appending(path: "Newer.derby")
        try makeEvent(at: newer)
        markAsNewerSchema(newer)
        let session = makeSession()
        try session.create(CreateEventForm(title: "Current", parent: root, home: root))
        let current = session.engine
        XCTAssertFalse(session.attemptOpen(newer))
        XCTAssertEqual(session.lastError, .newerSchema(newer))
        XCTAssertTrue(session.lastError?.message.contains("newer version") ?? false)
        XCTAssertTrue(session.engine === current)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Current")
        XCTAssertTrue(session.recents.urls.map(\.path).contains(newer.path) == false)
    }

    func testStartsWithNoEventOpenSoWelcomeShows() {
        let session = makeSession()
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.branding.windowTitle, "Worthy Derby")
        XCTAssertNil(session.branding.sidebarTitle)
        XCTAssertNil(session.branding.logoURL)
    }

    func testCreateMakesTheFolderOpensItAndSetsTheTitle() throws {
        let session = makeSession()
        let form = CreateEventForm(title: "Spring Derby", parent: root, home: root)
        try session.create(form)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Spring Derby")
        let folder = root.appending(path: "Spring Derby.derby")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "event.sqlite").path))
        XCTAssertEqual(session.recents.urls.map(\.lastPathComponent), ["Spring Derby.derby"])
    }

    func testCreateCreatesMissingParentFolders() throws {
        let session = makeSession()
        let parent = root.appending(path: "Derby/Events", directoryHint: .isDirectory)
        try session.create(CreateEventForm(title: "A", parent: parent, home: root))
        XCTAssertNotNil(session.engine)
    }

    func testCreateRefusesAnInvalidFormAndOpensNothing() {
        let session = makeSession()
        XCTAssertThrowsError(try session.create(CreateEventForm(title: " ", parent: root, home: root))) {
            XCTAssertEqual($0 as? EventSessionError, .invalidName)
        }
        let synced = CreateEventForm(
            title: "A", parent: root.appending(path: "Documents"), home: root)
        XCTAssertThrowsError(try session.create(synced)) {
            XCTAssertEqual($0 as? EventSessionError, .invalidName)
        }
        XCTAssertNil(session.engine)
        XCTAssertTrue(session.recents.urls.isEmpty)
    }

    func testCreateOverAnExistingFolderFailsAndKeepsTheOpenEvent() throws {
        let session = makeSession()
        try session.create(CreateEventForm(title: "One", parent: root, home: root))
        let first = session.engine
        XCTAssertThrowsError(
            try session.create(CreateEventForm(title: "One", parent: root, home: root))
        ) {
            XCTAssertEqual(
                $0 as? EventSessionError, .alreadyExists(root.appending(path: "One.derby")))
        }
        XCTAssertTrue(session.engine === first)
        XCTAssertEqual(session.engine?.snapshot.event.title, "One")
    }

    func testOpenLoadsAnExistingEventAndMovesItToTheFrontOfRecents() throws {
        let first = makeSession()
        try first.create(CreateEventForm(title: "One", parent: root, home: root))
        try first.create(CreateEventForm(title: "Two", parent: root, home: root))
        first.close()
        let session = makeSession()
        try session.open(root.appending(path: "One.derby"))
        XCTAssertEqual(session.engine?.snapshot.event.title, "One")
        XCTAssertEqual(session.recents.urls.map(\.lastPathComponent), ["One.derby", "Two.derby"])
    }

    func testOpeningAFolderThatIsNotAnEventFailsAndForgetsItFromRecents() throws {
        let empty = root.appending(path: "Empty.derby", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        var seeded = RecentEvents(storage: storage)
        seeded.record(empty)
        let reopened = EventSession(recents: RecentEvents(storage: storage))
        XCTAssertThrowsError(try reopened.open(empty)) {
            XCTAssertEqual($0 as? EventSessionError, .notAnEvent(empty))
        }
        XCTAssertNil(reopened.engine)
        XCTAssertTrue(reopened.recents.urls.isEmpty)
    }

    func testFailedOpenKeepsTheCurrentEvent() throws {
        let session = makeSession()
        try session.create(CreateEventForm(title: "One", parent: root, home: root))
        XCTAssertThrowsError(try session.open(root.appending(path: "Nope.derby")))
        XCTAssertEqual(session.engine?.snapshot.event.title, "One")
    }

    func testAttemptsReportFailuresInsteadOfThrowing() throws {
        let session = makeSession()
        XCTAssertFalse(session.attemptOpen(root.appending(path: "Nope.derby")))
        XCTAssertEqual(session.lastError, .notAnEvent(root.appending(path: "Nope.derby")))
        XCTAssertTrue(
            session.attemptCreate(CreateEventForm(title: "One", parent: root, home: root)))
        XCTAssertNil(session.lastError)
        XCTAssertNotNil(session.engine)
    }

    func testCloseReturnsToWelcome() throws {
        let session = makeSession()
        try session.create(CreateEventForm(title: "One", parent: root, home: root))
        session.close()
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.recents.urls.count, 1)
    }

    func testBrandingFollowsTitleChangesLive() throws {
        let session = makeSession()
        try session.create(CreateEventForm(title: "Spring", parent: root, home: root))
        XCTAssertEqual(session.branding.sidebarTitle, "SPRING")
        XCTAssertEqual(session.branding.windowTitle, "SPRING")
        try session.engine?.setTitle("Fall Classic")
        XCTAssertEqual(session.branding.sidebarTitle, "FALL CLASSIC")
        XCTAssertEqual(session.branding.windowTitle, "FALL CLASSIC")
    }

    func testEmptyStoredTitleShowsTheDefaultTitle() throws {
        let session = makeSession()
        try session.create(CreateEventForm(title: "Spring", parent: root, home: root))
        try session.engine?.setTitle("")
        XCTAssertEqual(session.branding.sidebarTitle, "WORTHY DERBY")
    }
}

final class EventBrandingTests: XCTestCase {
    func testTitleIsShownInCapitalsButNotChanged() {
        let branding = EventBranding(title: "Spring Derby", logoURL: nil)
        XCTAssertEqual(branding.sidebarTitle, "SPRING DERBY")
        XCTAssertEqual(branding.windowTitle, "SPRING DERBY")
    }

    func testLogoURLPassesThroughAndNoLogoMeansNoBox() {
        let url = URL(filePath: "/tmp/branding/logo.png")
        XCTAssertEqual(EventBranding(title: "A", logoURL: url).logoURL, url)
        XCTAssertNil(EventBranding(title: "A", logoURL: nil).logoURL)
    }
}

@MainActor
final class EventSessionBackupTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-session-backup-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private final class Rig {
        var tickers: [ManualTicker] = []
        var backups = RecordingBackups()
        var held: (folder: String, backups: RecordingBackups)?
    }

    private func makeSession(_ rig: Rig) -> EventSession {
        EventSession(
            recents: RecentEvents(storage: BackupStorage()), home: root,
            makeBackupTicker: {
                let ticker = ManualTicker()
                rig.tickers.append(ticker)
                return ticker
            },
            makeBackupCoordinator: { store, _, _ in
                if let held = rig.held, store.folder.lastPathComponent == held.folder {
                    return held.backups
                }
                return rig.backups
            })
    }

    private func isOpen(_ store: EventStore) -> Bool {
        (try? store.database.read { _ in true }) ?? false
    }

    private func create(_ session: EventSession, _ name: String) throws {
        try session.create(CreateEventForm(title: name, parent: root, home: root))
    }

    func testAnOpenEventRunsItsIntervalTimer() throws {
        let rig = Rig()
        let session = makeSession(rig)
        XCTAssertTrue(rig.tickers.isEmpty)
        try create(session, "One")
        XCTAssertEqual(rig.tickers.map(\.isRunning), [true])
    }

    func testClosingStopsTheTimerAndThenClosesTheStore() async throws {
        let rig = Rig()
        let session = makeSession(rig)
        try create(session, "One")
        let store = try XCTUnwrap(session.engine).store
        session.close()
        XCTAssertFalse(rig.tickers[0].isRunning)
        await session.waitForRetirement()
        XCTAssertFalse(isOpen(store))
    }

    func testClosingWaitsForABackupInFlightBeforeTheStoreCloses() async throws {
        let rig = Rig()
        let gate = Gate()
        rig.backups = RecordingBackups(holding: gate)
        let session = makeSession(rig)
        try create(session, "One")
        let engine = try XCTUnwrap(session.engine)
        try engine.updateSettings { $0.backupFolder = "/Volumes/Backup" }
        try engine.backUpNow()
        session.close()
        XCTAssertTrue(isOpen(engine.store))
        await gate.open()
        await session.waitForRetirement()
        let finished = await rig.backups.finished
        XCTAssertEqual(finished, 1)
        XCTAssertFalse(isOpen(engine.store))
    }

    func testALaterIdleStoreClosesWhileAnEarlierBackupStaysBlocked() async throws {
        let rig = Rig()
        let gate = Gate()
        rig.held = ("One.derby", RecordingBackups(holding: gate))
        let session = makeSession(rig)
        try create(session, "One")
        let first = try XCTUnwrap(session.engine)
        try first.updateSettings { $0.backupFolder = "/Volumes/Backup" }
        try first.backUpNow()
        try create(session, "Two")
        let second = try XCTUnwrap(session.engine)
        session.close()
        await session.waitForRetirement(of: second)
        XCTAssertFalse(isOpen(second.store))
        XCTAssertTrue(isOpen(first.store))
        await gate.open()
        await session.waitForRetirement()
        XCTAssertFalse(isOpen(first.store))
    }

    func testOpeningAnotherEventRetiresTheFirstOnesTimer() async throws {
        let rig = Rig()
        let session = makeSession(rig)
        try create(session, "One")
        try create(session, "Two")
        XCTAssertEqual(rig.tickers.map(\.isRunning), [false, true])
        await session.waitForRetirement()
    }

    func testBackUpNowFromTheMenuNeedsAnEventAndAFolder() throws {
        let rig = Rig()
        let session = makeSession(rig)
        XCTAssertNotNil(session.backUpNowBlocker)
        try create(session, "One")
        XCTAssertEqual(session.backUpNowBlocker, "Choose a backup folder first.")
        try session.engine?.updateSettings { $0.backupFolder = "/Volumes/Backup" }
        XCTAssertNil(session.backUpNowBlocker)
    }

    func testMenuBackUpNowRunsABackup() async throws {
        let rig = Rig()
        let session = makeSession(rig)
        try create(session, "One")
        try session.engine?.updateSettings { $0.backupFolder = "/Volumes/Backup" }
        session.backUpNow()
        await session.engine?.waitForBackups()
        let calls = await rig.backups.calls
        XCTAssertEqual(calls.count, 1)
    }
}

private final class BackupStorage: RecentEventsStoring, @unchecked Sendable {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

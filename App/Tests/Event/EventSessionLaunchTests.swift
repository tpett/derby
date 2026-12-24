import DerbyCore
import DerbyEngine
import DerbyStore
import SQLite3
import XCTest

@testable import DerbyApp

private final class MemoryOpenEvent: OpenEventStoring, @unchecked Sendable {
    var path: String?
    func load() -> String? { path }
    func save(_ path: String?) { self.path = path }
}

private final class MemoryRecents: RecentEventsStoring, @unchecked Sendable {
    var paths: [String] = []
    func load() -> [String] { paths }
    func save(_ paths: [String]) { self.paths = paths }
}

@MainActor
final class EventSessionLaunchTests: XCTestCase {
    private var root: URL!
    private var remembered: MemoryOpenEvent!
    private var recents: MemoryRecents!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-launch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        remembered = MemoryOpenEvent()
        recents = MemoryRecents()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func launch() -> EventSession {
        EventSession(
            recents: RecentEvents(storage: recents), home: root, openEventStorage: remembered)
    }

    private func makeEvent(at folder: URL, title: String) throws {
        let store = try EventStore.create(at: folder)
        try RaceEngine(store: store).setTitle(title)
        try store.close()
    }

    private func seedHeat(in folder: URL, status: HeatStatus) throws {
        let store = try EventStore.open(at: folder)
        try store.perform("seed-heat", at: Timestamp(Date())!) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "level-1", sequence: 1, kind: .scheduled, counts: true,
                status: status, scheduleID: nil)
            _ = try tx.insert(&heat)
        }
        try store.close()
    }

    func testRelaunchReopensTheEventThatWasOpen() throws {
        let first = launch()
        try first.create(CreateEventForm(title: "Spring", parent: root, home: root))
        let second = launch()
        second.restoreLastEvent()
        XCTAssertEqual(second.engine?.snapshot.event.title, "Spring")
        XCTAssertNil(second.lastError)
    }

    func testRelaunchWithNothingRememberedShowsWelcomeWithoutAnError() {
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNil(session.engine)
        XCTAssertNil(session.lastError)
    }

    func testRelaunchAfterClosingTheEventShowsWelcome() throws {
        let first = launch()
        try first.create(CreateEventForm(title: "Spring", parent: root, home: root))
        first.close()
        let second = launch()
        second.restoreLastEvent()
        XCTAssertNil(second.engine)
    }

    func testAnUnacknowledgedRecoveryStillShowsOnTheNextRelaunch() throws {
        let folder = root.appending(path: "Race Day.derby")
        try makeEvent(at: folder, title: "Race Day")
        try seedHeat(in: folder, status: .running)
        remembered.path = folder.path
        let first = launch()
        first.restoreLastEvent()
        let second = launch()
        second.restoreLastEvent()
        XCTAssertNotNil(second.engine?.interruptedHeatRecovery)
    }

    func testAnAcknowledgedRecoveryDoesNotReturnOnRelaunch() throws {
        let folder = root.appending(path: "Race Day.derby")
        try makeEvent(at: folder, title: "Race Day")
        try seedHeat(in: folder, status: .running)
        remembered.path = folder.path
        let first = launch()
        first.restoreLastEvent()
        try first.engine?.acknowledgeInterruptedHeatRecovery()
        let second = launch()
        second.restoreLastEvent()
        XCTAssertNotNil(second.engine)
        XCTAssertNil(second.engine?.interruptedHeatRecovery)
    }

    func testAnUnreadablePackageKeepsTheRememberedLocation() throws {
        let folder = root.appending(path: "Locked.derby", directoryHint: .isDirectory)
        try makeEvent(at: folder, title: "Locked")
        remembered.path = folder.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        }
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.lastError, .failed(.open, .permissionDenied))
        XCTAssertEqual(remembered.path, folder.path)
    }

    func testAnInaccessibleAncestorKeepsTheRememberedLocationAndIsNotReportedMissing() throws {
        let drive = root.appending(path: "Drive", directoryHint: .isDirectory)
        let folder = drive.appending(path: "Race Day.derby", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        try makeEvent(at: folder, title: "Race Day")
        remembered.path = folder.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: drive.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: drive.path)
        }
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.lastError, .failed(.open, .permissionDenied))
        XCTAssertEqual(remembered.path, folder.path)
    }

    func testAFolderThatIsNotAnEventIsForgottenOnRelaunch() throws {
        let folder = root.appending(path: "Empty.derby", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        remembered.path = folder.path
        let session = launch()
        session.restoreLastEvent()
        XCTAssertEqual(session.lastError, .notAnEvent(folder))
        XCTAssertNil(remembered.path)
    }

    func testRelaunchRestagesAnInterruptedHeatAndReportsIt() throws {
        let folder = root.appending(path: "Race Day.derby")
        try makeEvent(at: folder, title: "Race Day")
        try seedHeat(in: folder, status: .armed)
        remembered.path = folder.path
        let session = launch()
        session.restoreLastEvent()
        XCTAssertEqual(session.engine?.snapshot.schedule.heats.map(\.status), [.staged])
        XCTAssertEqual(session.engine?.interruptedHeatRecovery?.hadPendingResult, false)
    }

    func testRelaunchOfAnOrdinaryEventHasNoRecoveryNotice() throws {
        let folder = root.appending(path: "Calm.derby")
        try makeEvent(at: folder, title: "Calm")
        try seedHeat(in: folder, status: .queued)
        remembered.path = folder.path
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNotNil(session.engine)
        XCTAssertNil(session.engine?.interruptedHeatRecovery)
    }

    func testAMissingVolumeKeepsTheRememberedLocationAndRecoversWhenItReturns() throws {
        let volume = root.appending(path: "Volumes/Troop", directoryHint: .isDirectory)
        let folder = volume.appending(path: "Race Day.derby", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
        try makeEvent(at: folder, title: "Race Day")
        remembered.path = folder.path
        let away = root.appending(path: "Volumes/Troop-away", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: volume, to: away)

        let missing = launch()
        missing.restoreLastEvent()
        XCTAssertNil(missing.engine)
        XCTAssertEqual(missing.lastError, .missing(folder))
        XCTAssertEqual(remembered.path, folder.path)

        try FileManager.default.moveItem(at: away, to: volume)
        let back = launch()
        back.restoreLastEvent()
        XCTAssertEqual(back.engine?.snapshot.event.title, "Race Day")
    }

    func testANewerEventOnRelaunchIsReportedAndStillRemembered() throws {
        let folder = root.appending(path: "Future.derby", directoryHint: .isDirectory)
        try makeEvent(at: folder, title: "Future")
        var db: OpaquePointer?
        sqlite3_open(folder.appending(path: "event.sqlite").path, &db)
        sqlite3_exec(db, "INSERT INTO grdb_migrations (identifier) VALUES ('v999')", nil, nil, nil)
        sqlite3_close(db)
        remembered.path = folder.path
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNil(session.engine)
        XCTAssertEqual(session.lastError, .newerSchema(folder))
        XCTAssertEqual(remembered.path, folder.path)
    }

    func testRelaunchOpensARememberedEventInASyncedFolderWithoutAskingAgain() throws {
        let folder = root.appending(path: "Documents/Race Day.derby")
        try makeEvent(at: folder, title: "Race Day")
        remembered.path = folder.path
        let session = launch()
        session.restoreLastEvent()
        XCTAssertNil(session.pendingOpen)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Race Day")
    }
}

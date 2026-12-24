import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

private struct NoRecents: RecentEventsStoring {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

@MainActor
final class EventSessionDepartureTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-depart-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeEvent(_ name: String) throws -> URL {
        let folder = root.appending(path: "\(name).derby", directoryHint: .isDirectory)
        let store = try EventStore.create(at: folder)
        try RaceEngine(store: store).setTitle(name)
        try store.close()
        return folder
    }

    private func openSession(_ name: String = "Current") throws -> EventSession {
        let session = EventSession(recents: RecentEvents(storage: NoRecents()), home: root)
        try session.open(try makeEvent(name))
        return session
    }

    private func title(_ session: EventSession) -> String? { session.engine?.snapshot.event.title }

    func testOpeningAnotherEventWaitsForADirtyScreenAndKeepsTheCurrentEngine() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        _ = session.departures.register(model)
        let current = session.engine
        session.requestOpen(other)
        XCTAssertEqual(model.requests, 1)
        XCTAssertTrue(session.engine === current)
        model.answer(true)
        XCTAssertEqual(title(session), "Other")
    }

    func testKeepingTheEditsCancelsTheOpen() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.requestOpen(other)
        model.answer(false)
        XCTAssertEqual(title(session), "Current")
        XCTAssertNil(session.lastError)
    }

    func testACleanScreenDoesNotDelayTheOpen() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let clean = FakeExitModel(dirty: false)
        _ = session.departures.register(clean)
        session.requestOpen(other)
        XCTAssertEqual(title(session), "Other")
    }

    func testFinderOpensAndOpenRecentGoThroughTheSameGate() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.handleOpenURLs([other])
        XCTAssertEqual(model.requests, 1)
        XCTAssertEqual(title(session), "Current")
    }

    func testThePanelChoiceGoesThroughTheGate() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.chooseAndOpenEvent { other }
        XCTAssertEqual(model.requests, 1)
        XCTAssertEqual(title(session), "Current")
    }

    func testAHeatInProgressRefusesBeforeAnyoneIsAsked() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let engine = try XCTUnwrap(session.engine)
        try engine.store.perform("seed-heat", at: Timestamp(Date())!) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "level-1", sequence: 1, kind: .scheduled, counts: true,
                status: .running, scheduleID: nil)
            _ = try tx.insert(&heat)
        }
        try engine.reload()
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.requestOpen(other)
        XCTAssertEqual(session.lastError, .heatInProgress)
        XCTAssertEqual(model.requests, 0)
    }

    func testTheSyncedLocationConfirmationAsksAboutTheEditsBeforeOpening() throws {
        let session = try openSession()
        let synced = root.appending(path: "Documents/Synced.derby", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: synced.deletingLastPathComponent(), withIntermediateDirectories: true)
        let store = try EventStore.create(at: synced)
        try store.close()
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.requestOpen(synced)
        XCTAssertEqual(model.requests, 0)
        session.confirmPendingOpen()
        XCTAssertEqual(model.requests, 1)
        XCTAssertEqual(title(session), "Current")
        model.answer(true)
        XCTAssertNotEqual(title(session), "Current")
    }

    func testNewEventAndRestoreAskBeforeTheirSheetsOpen() throws {
        let session = try openSession()
        let model = FakeExitModel()
        _ = session.departures.register(model)
        session.beginCreate()
        XCTAssertFalse(session.isCreatingEvent)
        XCTAssertEqual(model.requests, 1)
        model.answer(true)
        XCTAssertTrue(session.isCreatingEvent)

        let restoring = try openSession("Second")
        let other = FakeExitModel()
        _ = restoring.departures.register(other)
        restoring.beginRestore()
        XCTAssertFalse(restoring.isRestoringBackup)
        other.answer(false)
        XCTAssertFalse(restoring.isRestoringBackup)
    }

    func testNewEventOpensItsSheetAtOnceWhenNothingIsDirty() throws {
        let session = try openSession()
        session.beginRestore()
        XCTAssertTrue(session.isRestoringBackup)
    }

    func testEveryDirtyRegistrationIsAskedInTurn() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let first = FakeExitModel()
        let second = FakeExitModel()
        _ = session.departures.register(first)
        _ = session.departures.register(second)
        session.requestOpen(other)
        XCTAssertEqual([first.requests, second.requests], [1, 0])
        first.answer(true)
        XCTAssertEqual(title(session), "Current")
        second.answer(true)
        XCTAssertEqual(title(session), "Other")
    }

    func testAnUnregisteredScreenIsNotAsked() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        let token = session.departures.register(model)
        session.departures.unregister(token)
        session.requestOpen(other)
        XCTAssertEqual(model.requests, 0)
        XCTAssertEqual(title(session), "Other")
    }

    func testTheDirectReplacementCallsRefuseWhileAnythingIsDirty() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        let model = FakeExitModel()
        _ = session.departures.register(model)
        XCTAssertThrowsError(try session.open(other)) {
            XCTAssertEqual($0 as? EventSessionError, .unsavedChanges)
        }
        XCTAssertFalse(
            session.attemptCreate(CreateEventForm(title: "New", parent: root, home: root)))
        XCTAssertEqual(session.createError, .unsavedChanges)
        XCTAssertFalse(session.close())
        XCTAssertEqual(title(session), "Current")
    }

    func testAScreenGoneAwayWithoutUnregisteringDoesNotBlockReplacement() throws {
        let session = try openSession()
        let other = try makeEvent("Other")
        autoreleasepool { _ = session.departures.register(FakeExitModel()) }
        session.requestOpen(other)
        XCTAssertEqual(title(session), "Other")
    }
}

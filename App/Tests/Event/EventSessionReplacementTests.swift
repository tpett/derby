import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

private struct NoRecents: RecentEventsStoring {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

@MainActor
final class EventSessionReplacementTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-replace-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeSession() -> EventSession {
        EventSession(recents: RecentEvents(storage: NoRecents()), home: root)
    }

    private func makeEvent(_ name: String, folderName: String? = nil) throws -> URL {
        let folder = root.appending(path: "\(folderName ?? name).derby", directoryHint: .isDirectory)
        let store = try EventStore.create(at: folder)
        try RaceEngine(store: store).setTitle(name)
        try store.close()
        return folder
    }

    private func startHeat(in session: EventSession, status: HeatStatus) throws {
        let engine = try XCTUnwrap(session.engine)
        try engine.store.perform("seed-heat", at: Timestamp(Date())!) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "level-1", sequence: 1, kind: .scheduled, counts: true,
                status: status, scheduleID: nil)
            _ = try tx.insert(&heat)
        }
        try engine.reload()
    }

    private func racingSession(_ status: HeatStatus = .running) throws -> (EventSession, URL) {
        let current = try makeEvent("Current", folderName: "Current-\(UUID().uuidString)")
        let session = makeSession()
        try session.open(current)
        try startHeat(in: session, status: status)
        return (session, current)
    }

    func testAnotherEventCannotReplaceOneThatIsRacing() throws {
        let other = try makeEvent("Other")
        for status in [HeatStatus.armed, .running] {
            let (session, _) = try racingSession(status)
            let engine = session.engine
            session.requestOpen(other)
            XCTAssertEqual(session.lastError, .heatInProgress)
            XCTAssertTrue(session.engine === engine)
            XCTAssertEqual(session.engine?.snapshot.schedule.heats.map(\.status), [status])
        }
    }

    func testOpeningTheCurrentPackageDuringAHeatChangesNothing() throws {
        let (session, current) = try racingSession()
        let engine = session.engine
        session.requestOpen(current)
        XCTAssertTrue(session.engine === engine)
        XCTAssertEqual(session.engine?.snapshot.schedule.heats.map(\.status), [.running])
        XCTAssertNil(session.lastError)
    }

    func testOpeningTheCurrentPackageWhenIdleIsANoOp() throws {
        let current = try makeEvent("Current")
        let session = makeSession()
        try session.open(current)
        let engine = session.engine
        session.requestOpen(current)
        XCTAssertTrue(session.engine === engine)
    }

    func testConfirmingASyncedOpenRechecksTheRace() throws {
        let synced = root.appending(path: "Documents/Synced.derby", directoryHint: .isDirectory)
        let store = try EventStore.create(at: synced)
        try store.close()
        let current = try makeEvent("Current")
        let session = makeSession()
        try session.open(current)
        session.requestOpen(synced)
        XCTAssertNotNil(session.pendingOpen)
        try startHeat(in: session, status: .running)
        let engine = session.engine
        session.confirmPendingOpen()
        XCTAssertEqual(session.lastError, .heatInProgress)
        XCTAssertTrue(session.engine === engine)
    }

    func testFinderOpensAreRefusedDuringAHeat() throws {
        let other = try makeEvent("Other")
        let (session, _) = try racingSession()
        session.handleOpenURLs([other])
        XCTAssertEqual(session.lastError, .heatInProgress)
    }

    func testCreatingAnEventIsRefusedDuringAHeat() throws {
        let (session, _) = try racingSession()
        XCTAssertFalse(
            session.attemptCreate(CreateEventForm(title: "New", parent: root, home: root)))
        XCTAssertEqual(session.createError, .heatInProgress)
    }

    func testTheOpenPanelIsNotShownDuringAHeat() throws {
        let (session, _) = try racingSession()
        var shown = false
        session.chooseAndOpenEvent {
            shown = true
            return nil
        }
        XCTAssertFalse(shown)
        XCTAssertEqual(session.lastError, .heatInProgress)
    }

    func testAHeatStartedWhileThePanelIsOpenStillBlocksTheChosenPackage() throws {
        let other = try makeEvent("Other")
        let current = try makeEvent("Current")
        let session = makeSession()
        try session.open(current)
        let engine = session.engine
        session.chooseAndOpenEvent {
            try? self.startHeat(in: session, status: .running)
            return other
        }
        XCTAssertEqual(session.lastError, .heatInProgress)
        XCTAssertTrue(session.engine === engine)
        XCTAssertEqual(session.engine?.snapshot.schedule.heats.map(\.status), [.running])
    }

    func testReplacementIsRefusedWhileTheTimerIsSuspendedMidArm() async throws {
        let other = try makeEvent("Other")
        let current = try makeEvent("Current")
        let session = makeSession()
        try session.open(current)
        try startHeat(in: session, status: .staged)
        let engine = try XCTUnwrap(session.engine)
        let heat = try XCTUnwrap(engine.snapshot.schedule.heats.first)
        let latch = Latch()
        try await engine.attachTimer(StubTimer(resetLatch: latch))
        let arming = Task { try await engine.armTimer(heat: Int64(heat.id)) }
        await latch.waitUntilEntered()
        session.requestOpen(other)
        XCTAssertEqual(session.lastError, .heatInProgress)
        XCTAssertTrue(session.engine === engine)
        await latch.release()
        try await arming.value
        session.lastError = nil
        session.requestOpen(other)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Other")
    }

    func testThePanelChoiceOpensWhenIdle() throws {
        let other = try makeEvent("Other")
        let session = makeSession()
        session.chooseAndOpenEvent { other }
        XCTAssertEqual(session.engine?.snapshot.event.title, "Other")
    }

    func testAStagedHeatMayBeReplaced() throws {
        let other = try makeEvent("Other")
        let (session, _) = try racingSession(.staged)
        session.requestOpen(other)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Other")
    }

    func testTheRefusalSaysToFinishTheHeatFirst() {
        XCTAssertTrue(EventSessionError.heatInProgress.message.contains("heat"))
        XCTAssertEqual(EventSessionError.heatInProgress.title, "Heat In Progress")
    }
}

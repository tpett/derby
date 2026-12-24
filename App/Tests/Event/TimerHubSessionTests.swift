import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

private final class HubStorage: RecentEventsStoring, @unchecked Sendable {
    var paths: [String] = []
    func load() -> [String] { paths }
    func save(_ paths: [String]) { self.paths = paths }
}

@MainActor
final class TimerHubSessionTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-hub-session-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeSession() -> EventSession {
        EventSession(recents: RecentEvents(storage: HubStorage()), home: root)
    }

    private func makeEvent(_ name: String) throws -> URL {
        let folder = root.appending(path: name, directoryHint: .isDirectory)
        try EventStore.create(at: folder).close()
        return folder
    }

    func testNoEventMeansNoTimerHub() {
        XCTAssertNil(makeSession().timerHub)
    }

    func testOpeningAnEventGivesItsOwnHub() throws {
        let session = makeSession()
        try session.open(try makeEvent("A.derby"))
        let first = try XCTUnwrap(session.timerHub)
        XCTAssertTrue(first.engine === session.engine)
        try session.open(try makeEvent("B.derby"))
        let second = try XCTUnwrap(session.timerHub)
        XCTAssertFalse(first === second)
        XCTAssertTrue(second.engine === session.engine)
    }

    func testClosingTheEventDropsTheHub() throws {
        let session = makeSession()
        try session.open(try makeEvent("A.derby"))
        session.close()
        XCTAssertNil(session.timerHub)
    }

    func testReplacingTheEventDetachesTheOldSimulator() async throws {
        let session = makeSession()
        try session.open(try makeEvent("A.derby"))
        let old = try XCTUnwrap(session.timerHub)
        try await old.select(.simulator)
        try session.open(try makeEvent("B.derby"))
        await waitUntil { old.engine.timerState.connection == .detached }
        XCTAssertFalse(old.isSimulatorActive)
        XCTAssertFalse(try XCTUnwrap(session.timerHub).isSimulatorActive)
    }
}

final class SimulatorLabelTests: XCTestCase {
    func testTheLabelIsTheWordSimulatorInCapitals() {
        XCTAssertEqual(SimulatorLabel.text, "SIMULATOR")
        XCTAssertFalse(SimulatorLabel.accessibilityText.isEmpty)
    }

    func testTheBannerShowsOnEveryManagementScreenWhileTheSimulatorIsActive() {
        for screen in SidebarScreen.allCases {
            XCTAssertTrue(SimulatorLabel.isShown(on: screen, simulatorActive: true), "\(screen)")
            XCTAssertFalse(SimulatorLabel.isShown(on: screen, simulatorActive: false), "\(screen)")
        }
    }
}

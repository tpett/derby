import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

private final class Remembered: OpenEventStoring, @unchecked Sendable {
    var path: String?
    func load() -> String? { path }
    func save(_ path: String?) { self.path = path }
}

private struct NoRecents: RecentEventsStoring {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

@MainActor
final class EventLaunchTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-coordinator-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testLaunchReopensTheRememberedEvent() throws {
        let folder = root.appending(path: "Race Day.derby", directoryHint: .isDirectory)
        let store = try EventStore.create(at: folder)
        try RaceEngine(store: store).setTitle("Race Day")
        try store.close()
        let remembered = Remembered()
        remembered.path = folder.path
        let session = EventLaunch.start(recents: NoRecents(), openEvent: remembered, home: root)
        XCTAssertEqual(session.engine?.snapshot.event.title, "Race Day")
    }

    func testLaunchWithNothingRememberedShowsWelcome() {
        let session = EventLaunch.start(recents: NoRecents(), openEvent: Remembered(), home: root)
        XCTAssertNil(session.engine)
        XCTAssertNil(session.lastError)
    }

    func testAnEmptyRememberedPathMeansNothingIsRemembered() {
        let remembered = Remembered()
        remembered.path = ""
        let session = EventLaunch.start(recents: NoRecents(), openEvent: remembered, home: root)
        XCTAssertNil(session.engine)
        XCTAssertNil(session.lastError)
    }
}

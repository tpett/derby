import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

private final class MemoryRecents: RecentEventsStoring, @unchecked Sendable {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}

@MainActor
final class SettingsSessionTests: XCTestCase {
    func testSettingsEditedThroughTheSessionEngineReachTheSessionBranding() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "derby-settings-session-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "Spring.derby")
        try EventStore.create(at: folder).close()

        let session = EventSession(recents: RecentEvents(storage: MemoryRecents()), home: root)
        session.requestOpen(folder)
        let engine = try XCTUnwrap(session.engine)
        let model = SettingsModel(engine: engine)
        model.title = "Spring Derby"
        model.commit(.title)

        XCTAssertEqual(session.branding.windowTitle, "Spring Derby")
    }
}

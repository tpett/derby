import XCTest

@testable import DerbyApp

private final class MemoryStorage: RecentEventsStoring, @unchecked Sendable {
    var paths: [String]
    init(_ paths: [String] = []) { self.paths = paths }
    func load() -> [String] { paths }
    func save(_ paths: [String]) { self.paths = paths }
}

final class RecentEventsTests: XCTestCase {
    private func url(_ name: String) -> URL { URL(filePath: "/tmp/\(name).derby", directoryHint: .isDirectory) }

    func testClearEmptiesTheListAndTheStorage() {
        let storage = MemoryStorage()
        var recents = RecentEvents(storage: storage)
        recents.record(url("a"))
        recents.clear()
        XCTAssertEqual(recents.urls, [])
        XCTAssertEqual(storage.paths, [])
        XCTAssertEqual(RecentEvents(storage: storage).urls, [])
    }

    func testStartsEmptyWithEmptyStorage() {
        XCTAssertEqual(RecentEvents(storage: MemoryStorage()).urls, [])
    }

    func testMostRecentFirst() {
        var recents = RecentEvents(storage: MemoryStorage())
        recents.record(url("a"))
        recents.record(url("b"))
        XCTAssertEqual(recents.urls.map(\.lastPathComponent), ["b.derby", "a.derby"])
    }

    func testRecordingAgainMovesToFrontWithoutDuplicating() {
        var recents = RecentEvents(storage: MemoryStorage())
        recents.record(url("a"))
        recents.record(url("b"))
        recents.record(url("a"))
        XCTAssertEqual(recents.urls.map(\.lastPathComponent), ["a.derby", "b.derby"])
    }

    func testTrailingSlashAndDotSegmentsCountAsTheSameFolder() {
        var recents = RecentEvents(storage: MemoryStorage())
        recents.record(URL(filePath: "/tmp/a.derby/"))
        recents.record(URL(filePath: "/tmp/x/../a.derby"))
        XCTAssertEqual(recents.urls.count, 1)
    }

    func testListIsCappedAtTheLimitDroppingTheOldest() {
        var recents = RecentEvents(storage: MemoryStorage())
        for index in 0..<(RecentEvents.limit + 3) { recents.record(url("e\(index)")) }
        XCTAssertEqual(recents.urls.count, RecentEvents.limit)
        XCTAssertEqual(recents.urls.first?.lastPathComponent, "e\(RecentEvents.limit + 2).derby")
        XCTAssertFalse(recents.urls.contains { $0.lastPathComponent == "e0.derby" })
    }

    func testRemoveDropsOnlyThatEntry() {
        var recents = RecentEvents(storage: MemoryStorage())
        recents.record(url("a"))
        recents.record(url("b"))
        recents.remove(url("a"))
        XCTAssertEqual(recents.urls.map(\.lastPathComponent), ["b.derby"])
        recents.remove(url("missing"))
        XCTAssertEqual(recents.urls.count, 1)
    }

    func testChangesPersistThroughStorage() {
        let storage = MemoryStorage()
        var first = RecentEvents(storage: storage)
        first.record(url("a"))
        first.record(url("b"))
        first.remove(url("a"))
        XCTAssertEqual(RecentEvents(storage: storage).urls.map(\.lastPathComponent), ["b.derby"])
    }

    func testStoredRelativeOrDuplicatePathsAreIgnoredOnLoad() {
        let storage = MemoryStorage(["relative/a.derby", "/tmp/a.derby", "/tmp/a.derby/", ""])
        XCTAssertEqual(RecentEvents(storage: storage).urls.map(\.path), ["/tmp/a.derby"])
    }

    func testStoredListLongerThanTheLimitIsTruncated() {
        let storage = MemoryStorage((0..<(RecentEvents.limit + 5)).map { "/tmp/e\($0).derby" })
        XCTAssertEqual(RecentEvents(storage: storage).urls.count, RecentEvents.limit)
    }
}

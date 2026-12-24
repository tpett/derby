import DerbyEngine
import DerbyStore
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
        EventSession(recents: RecentEvents(storage: storage))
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

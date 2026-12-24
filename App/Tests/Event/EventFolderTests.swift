import XCTest

@testable import DerbyApp

final class EventFolderTests: XCTestCase {
    func testFolderNameAppendsDerbyExtension() {
        XCTAssertEqual(EventFolder.folderName(for: "Spring Derby 2026"), "Spring Derby 2026.derby")
    }

    func testExistingExtensionIsNotDoubled() {
        XCTAssertEqual(EventFolder.folderName(for: "Fall.derby"), "Fall.derby")
    }

    func testPathSeparatorsAndControlCharactersBecomeDashes() {
        XCTAssertEqual(EventFolder.folderName(for: "a/b:c\\d"), "a-b-c-d.derby")
        XCTAssertEqual(EventFolder.folderName(for: "a\u{0}b\u{7}c"), "a-b-c.derby")
    }

    func testWhitespaceIsTrimmedAndCollapsed() {
        XCTAssertEqual(EventFolder.folderName(for: "  Fall \n  Race\t 1  "), "Fall Race 1.derby")
    }

    func testLeadingDotsAreStrippedSoTheFolderIsNeverHidden() {
        XCTAssertEqual(EventFolder.folderName(for: " ..hidden"), "hidden.derby")
    }

    func testNamesWithNothingUsableAreRejected() {
        for name in ["", "   ", "\n\t", "...", ". . ."] {
            XCTAssertNil(EventFolder.folderName(for: name), "\(name.debugDescription)")
        }
    }

    func testLongNamesAreTruncatedToTheLimit() {
        let name = EventFolder.folderName(for: String(repeating: "x", count: 200))
        XCTAssertEqual(name, String(repeating: "x", count: EventFolder.maxNameLength) + ".derby")
    }

    func testTruncationDoesNotLeaveTrailingSpace() {
        let title = String(repeating: "x", count: EventFolder.maxNameLength - 1) + " tail"
        XCTAssertEqual(
            EventFolder.folderName(for: title),
            String(repeating: "x", count: EventFolder.maxNameLength - 1) + ".derby")
    }

    func testDefaultParentIsInsideApplicationSupport() {
        let support = URL(filePath: "/Users/test/Library/Application Support", directoryHint: .isDirectory)
        XCTAssertEqual(
            EventFolder.defaultParent(applicationSupport: support).path,
            "/Users/test/Library/Application Support/Derby")
    }

    func testFolderURLJoinsParentAndSanitisedName() {
        let parent = URL(filePath: "/tmp/events", directoryHint: .isDirectory)
        XCTAssertEqual(EventFolder.url(in: parent, title: "A/B")?.path, "/tmp/events/A-B.derby")
        XCTAssertNil(EventFolder.url(in: parent, title: "  "))
    }

    private let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}"

    func testFolderNameNeverExceedsTheFilesystemLimitInBytes() {
        let name = EventFolder.folderName(for: String(repeating: family, count: 40))
        XCTAssertNotNil(name)
        XCTAssertLessThanOrEqual(name?.utf8.count ?? 0, EventFolder.maxFileNameBytes)
    }

    func testTruncationKeepsWholeGraphemes() throws {
        let name = try XCTUnwrap(EventFolder.folderName(for: String(repeating: family, count: 40)))
        let stem = String(name.dropLast(".derby".count))
        XCTAssertEqual(stem, String(repeating: family, count: stem.count))
        XCTAssertEqual(stem.count, (EventFolder.maxFileNameBytes - 6) / family.utf8.count)
    }

    func testMultiByteTextWithinTheLimitIsKept() {
        XCTAssertEqual(EventFolder.folderName(for: "Course Été"), "Course Été.derby")
    }

    func testASingleGraphemeLargerThanTheLimitIsRejected() {
        let zalgo = "a" + String(repeating: "\u{0301}", count: 200)
        XCTAssertNil(EventFolder.folderName(for: zalgo))
        XCTAssertNil(EventFolder.folderName(for: "ok " + zalgo))
    }
}

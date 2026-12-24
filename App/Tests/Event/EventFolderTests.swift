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
}

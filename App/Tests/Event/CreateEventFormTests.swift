import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

final class CreateEventFormTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let support = URL(
        filePath: "/Users/test/Library/Application Support", directoryHint: .isDirectory)

    private func form(title: String = "", parent: URL? = nil) -> CreateEventForm {
        CreateEventForm(
            title: title, parent: parent ?? EventFolder.defaultParent(applicationSupport: support),
            home: home)
    }

    func testEmptyTitleCannotCreateAndSaysWhy() {
        for title in ["", "   "] {
            let form = form(title: title)
            XCTAssertFalse(form.canCreate)
            XCTAssertEqual(form.disabledReason, "Enter an event name.")
            XCTAssertNil(form.folderURL)
        }
    }

    func testTitleOverTheEngineLimitCannotCreate() {
        let tooLong = form(title: String(repeating: "x", count: RaceEngine.maxTitleLength + 1))
        XCTAssertFalse(tooLong.canCreate)
        XCTAssertNotNil(tooLong.disabledReason)
        XCTAssertTrue(form(title: String(repeating: "x", count: RaceEngine.maxTitleLength)).canCreate)
    }

    func testValidTitleInApplicationSupportCreatesWithoutWarning() {
        let form = form(title: "Spring Derby")
        XCTAssertTrue(form.canCreate)
        XCTAssertNil(form.disabledReason)
        XCTAssertNil(form.warning)
        XCTAssertEqual(
            form.folderURL?.path, "/Users/test/Library/Application Support/Derby/Spring Derby.derby")
    }

    func testSyncedParentBlocksCreateUntilAcknowledged() {
        var form = form(title: "Spring", parent: home.appending(path: "Documents"))
        XCTAssertEqual(form.warning?.location, .documents)
        XCTAssertFalse(form.canCreate)
        XCTAssertNotNil(form.disabledReason)
        form.acknowledgedWarning = true
        XCTAssertTrue(form.canCreate)
        XCTAssertNil(form.disabledReason)
    }

    func testChangingParentClearsAcknowledgement() {
        var form = form(title: "Spring", parent: home.appending(path: "Desktop"))
        form.acknowledgedWarning = true
        form.parent = home.appending(path: "Documents")
        XCTAssertFalse(form.acknowledgedWarning)
        XCTAssertFalse(form.canCreate)
    }

    func testAcknowledgementDoesNotBypassAnInvalidTitle() {
        var form = form(title: " ", parent: home.appending(path: "Desktop"))
        form.acknowledgedWarning = true
        XCTAssertFalse(form.canCreate)
        XCTAssertEqual(form.disabledReason, "Enter an event name.")
    }
}

import XCTest

@testable import DerbyApp

final class EventPanelConfigurationTests: XCTestCase {
    func testOpenPanelCanSelectDerbyPackagesAsWellAsPlainFolders() {
        let open = EventPanelConfiguration.openEvent
        XCTAssertTrue(open.canChooseFiles)
        XCTAssertTrue(open.canChooseDirectories)
        XCTAssertFalse(open.treatsFilePackagesAsDirectories)
    }

    func testParentPanelChoosesOnlyFolders() {
        let parent = EventPanelConfiguration.eventLocation
        XCTAssertFalse(parent.canChooseFiles)
        XCTAssertTrue(parent.canChooseDirectories)
        XCTAssertTrue(parent.canCreateDirectories)
    }
}

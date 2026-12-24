import XCTest

@testable import DerbyApp

final class SidebarTests: XCTestCase {
    func testSixScreensInOrderOnOptionCommandDigits() {
        XCTAssertEqual(
            SidebarScreen.allCases.map(\.title),
            [
                "Race Control", "Roster & Check-in", "Heat Schedule", "Design Judging", "Timer & Display",
                "Event Settings",
            ]
        )
        XCTAssertEqual(SidebarScreen.allCases.map(\.shortcutDigit), ["1", "2", "3", "4", "5", "6"])
    }
}

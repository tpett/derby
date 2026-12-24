import XCTest

@testable import DerbyApp

final class PrintCommandTests: XCTestCase {
    func testWithAnEventOpenEveryScreenPrintsTheCheckInSheet() {
        for screen in SidebarScreen.allCases {
            XCTAssertEqual(PrintCommand.resolve(screen: screen, hasEvent: true), .checkInSheet)
        }
    }

    func testWithoutAnEventPrintingIsDisabledWithAReason() {
        for screen in SidebarScreen.allCases {
            XCTAssertEqual(
                PrintCommand.resolve(screen: screen, hasEvent: false),
                .unavailable("Open or create an event to print its check-in sheet."))
        }
    }

    func testTheMenuTitleCarriesTheReasonWhenDisabled() {
        XCTAssertEqual(
            PrintCommand.menuTitle(for: .checkInSheet), "Print Check-in Sheet…")
        XCTAssertEqual(
            PrintCommand.menuTitle(for: .unavailable("Open an event.")),
            "Print… (Open an event.)")
    }
}

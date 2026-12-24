import XCTest

@testable import DerbyApp

final class PrintCommandTests: XCTestCase {
    func testWithAnEventOpenEveryScreenButJudgingPrintsTheCheckInSheet() {
        for screen in SidebarScreen.allCases where screen != .judging {
            XCTAssertEqual(PrintCommand.resolve(screen: screen, hasEvent: true), .checkInSheet)
        }
    }

    func testJudgingPrintsBallotsWhenThereIsAnEvent() {
        XCTAssertEqual(PrintCommand.resolve(screen: .judging, hasEvent: true), .ballots)
        XCTAssertEqual(
            PrintCommand.resolve(screen: .judging, hasEvent: true, ballotBlocker: nil), .ballots)
    }

    func testJudgingWithABallotBlockerIsDisabledWithThatReason() {
        XCTAssertEqual(
            PrintCommand.resolve(
                screen: .judging, hasEvent: true, ballotBlocker: "Add a judge to print ballots."),
            .unavailable("Add a judge to print ballots."))
        XCTAssertEqual(
            PrintCommand.resolve(
                screen: .roster, hasEvent: true, ballotBlocker: "Add a judge to print ballots."),
            .checkInSheet)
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
        XCTAssertEqual(PrintCommand.menuTitle(for: .ballots), "Print Ballots…")
        XCTAssertEqual(
            PrintCommand.menuTitle(for: .unavailable("Open an event.")),
            "Print… (Open an event.)")
    }
}

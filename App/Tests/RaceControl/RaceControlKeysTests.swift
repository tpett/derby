import SwiftUI
import XCTest

@testable import DerbyApp

final class RaceControlKeysTests: XCTestCase {
    func testReturnAcceptsOnlyWhenNoFieldHasFocus() {
        XCTAssertTrue(RaceControlKeys.returnAccepts(fieldFocused: false))
        XCTAssertFalse(RaceControlKeys.returnAccepts(fieldFocused: true))
    }

    func testNewEventYieldsCommandNToStagingOnRaceControlOnly() {
        XCTAssertEqual(
            RaceControlKeys.newEventModifiers(selection: .raceControl, hasEvent: true),
            [.command, .option])
        for screen in SidebarScreen.allCases where screen != .raceControl {
            XCTAssertEqual(
                RaceControlKeys.newEventModifiers(selection: screen, hasEvent: true), [.command])
        }
    }

    func testNewEventKeepsCommandNWhenNoEventIsOpen() {
        XCTAssertEqual(
            RaceControlKeys.newEventModifiers(selection: .raceControl, hasEvent: false), [.command])
    }
}

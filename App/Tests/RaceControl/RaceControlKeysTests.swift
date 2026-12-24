import SwiftUI
import XCTest

@testable import DerbyApp

final class RaceControlKeysTests: XCTestCase {
    func testReturnAcceptsOnlyWhenNoFieldHasFocus() {
        XCTAssertTrue(RaceControlKeys.returnAccepts(focus: nil))
        XCTAssertFalse(RaceControlKeys.returnAccepts(focus: .current(lane: 2)))
    }

    func testAFieldOfACompletedHeatsEditorAlsoKeepsReturn() {
        XCTAssertFalse(RaceControlKeys.returnAccepts(focus: .completed(heat: 7, lane: 1)))
    }

    func testNewEventHasOneStableShortcutEverywhere() {
        XCTAssertEqual(AppShortcuts.newEventModifiers, [.command, .option])
        XCTAssertEqual(AppShortcuts.newEventKey, "n")
    }

    func testNoRaceControlCommandSharesAShortcutWithNewEventOrWithAnother() {
        var seen: [String] = ["\(AppShortcuts.newEventKey.character)-\(AppShortcuts.newEventModifiers.rawValue)"]
        for command in RaceControlCommand.allCases {
            let id = "\(command.key.character)-\(command.modifiers.rawValue)"
            XCTAssertFalse(seen.contains(id), "\(command)")
            seen.append(id)
        }
    }

    func testTheCommandKeysAreCommandNAndCommandR() {
        XCTAssertEqual(RaceControlCommand.stageNext.key, "n")
        XCTAssertEqual(RaceControlCommand.stageNext.modifiers, .command)
        XCTAssertEqual(RaceControlCommand.rerun.key, "r")
        XCTAssertEqual(RaceControlCommand.rerun.modifiers, .command)
    }
}

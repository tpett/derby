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

    func testSpaceAndArrowsDriveTheProjectorOnlyWhenNoTimeFieldHasFocus() {
        XCTAssertTrue(RaceControlKeys.routesToDisplay(focus: nil))
        XCTAssertFalse(RaceControlKeys.routesToDisplay(focus: .current(lane: 1)))
        XCTAssertFalse(RaceControlKeys.routesToDisplay(focus: .completed(heat: 3, lane: 2)))
    }

    func testProjectorKeysMapToThePagerKeysAndOtherKeysAreLeftAlone() {
        XCTAssertEqual(RaceControlKeys.displayKey(for: .space), .space)
        XCTAssertEqual(RaceControlKeys.displayKey(for: .leftArrow), .leftArrow)
        XCTAssertEqual(RaceControlKeys.displayKey(for: .downArrow), .downArrow)
        XCTAssertEqual(RaceControlKeys.displayKey(for: .return), .space)
        XCTAssertNil(RaceControlKeys.displayKey(for: "a"))
    }

    func testReturnGoesToAFocusedTimeFieldFirst() {
        XCTAssertEqual(RaceControlKeys.returnTarget(focus: .current(lane: 1), displayTakesKeys: true), .field)
        XCTAssertEqual(RaceControlKeys.returnTarget(focus: .current(lane: 1), displayTakesKeys: false), .field)
    }

    func testARevealOrPagerSceneConsumesReturnBeforeAcceptResult() {
        XCTAssertEqual(RaceControlKeys.returnTarget(focus: nil, displayTakesKeys: true), .display)
        XCTAssertFalse(RaceControlKeys.returnAccepts(focus: nil, displayTakesKeys: true))
    }

    func testOtherwiseReturnAcceptsTheResult() {
        XCTAssertEqual(RaceControlKeys.returnTarget(focus: nil, displayTakesKeys: false), .accept)
        XCTAssertTrue(RaceControlKeys.returnAccepts(focus: nil, displayTakesKeys: false))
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

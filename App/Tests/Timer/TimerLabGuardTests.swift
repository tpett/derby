import DerbyEngine
import DerbyTimer
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class TimerLabGuardTests: XCTestCase {
    private let fixFirst = "Fix the highlighted fields first."

    private func makeLab(_ f: SettingsFixture) -> TimerLabModel {
        TimerLabModel(
            hub: makeHub(f), store: TimerProfileStore(directory: f.scratch.appendingPathComponent("profiles")))
    }

    private func profileFile(_ f: SettingsFixture, _ id: String) -> URL {
        f.scratch.appendingPathComponent("profiles").appendingPathComponent("\(id).json")
    }

    private func dirtyCustomLab(_ f: SettingsFixture) -> TimerLabModel {
        let lab = makeLab(f)
        lab.duplicate()
        lab.draft.serial.baudRate = 19200
        return lab
    }

    func testSwitchingAwayFromEditsWaitsForADecisionAndCancelKeepsThem() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            let editing = lab.selectedID
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertEqual(lab.pendingChange, .select(BuiltInTimerProfiles.dtx000.id))
            XCTAssertEqual(lab.selectedID, editing)
            XCTAssertEqual(lab.draft.serial.baudRate, 19200)
            lab.cancelPendingChange()
            XCTAssertNil(lab.pendingChange)
            XCTAssertEqual(lab.selectedID, editing)
            XCTAssertEqual(lab.draft.serial.baudRate, 19200)
            XCTAssertTrue(lab.isDirty)
        }
    }

    func testDiscardingSwitchesAndRestoresTheSavedCopy() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            let editing = lab.selectedID
            lab.select(BuiltInTimerProfiles.dtx000.id)
            lab.discardAndContinue()
            XCTAssertEqual(lab.selectedID, BuiltInTimerProfiles.dtx000.id)
            XCTAssertNil(lab.pendingChange)
            lab.select(editing)
            XCTAssertEqual(lab.draft.serial.baudRate, BuiltInTimerProfiles.all[0].serial.baudRate)
            XCTAssertFalse(lab.isDirty)
        }
    }

    func testSavingBeforeSwitchingPersistsTheEditsThenSwitches() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            lab.select(BuiltInTimerProfiles.dtx000.id)
            lab.saveAndContinue()
            XCTAssertEqual(lab.selectedID, BuiltInTimerProfiles.dtx000.id)
            XCTAssertEqual(lab.custom.first?.serial.baudRate, 19200)
        }
    }

    func testAnInvalidDraftCannotBeSavedWhileLeavingButCanStillBeCancelled() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let editing = lab.selectedID
            lab.draft.serial.dataBits = 9
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertFalse(lab.canSaveBeforeLeaving)
            lab.saveAndContinue()
            XCTAssertEqual(lab.selectedID, editing)
            XCTAssertEqual(lab.custom.first?.serial.dataBits, 8)
            XCTAssertEqual(lab.pendingChange, .select(BuiltInTimerProfiles.dtx000.id))
            lab.cancelPendingChange()
            XCTAssertEqual(lab.draft.serial.dataBits, 9)
        }
    }

    func testDoneWaitsForADecisionWhenThereAreEdits() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            var closed = 0
            lab.closeHandler = { closed += 1 }
            lab.close()
            XCTAssertEqual(closed, 0)
            XCTAssertEqual(lab.pendingChange, .close)
            lab.cancelPendingChange()
            XCTAssertEqual(closed, 0)
            lab.close()
            lab.discardAndContinue()
            XCTAssertEqual(closed, 1)
        }
    }

    func testSavingBeforeDoneClosesAfterPersisting() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            var closed = 0
            lab.closeHandler = { closed += 1 }
            lab.close()
            lab.saveAndContinue()
            XCTAssertEqual(closed, 1)
            XCTAssertEqual(lab.custom.first?.serial.baudRate, 19200)
        }
    }

    func testCleanProfilesSwitchAndCloseWithoutAsking() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            var closed = 0
            lab.closeHandler = { closed += 1 }
            lab.duplicate()
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertNil(lab.pendingChange)
            XCTAssertEqual(lab.selectedID, BuiltInTimerProfiles.dtx000.id)
            lab.close()
            XCTAssertEqual(closed, 1)
        }
    }

    func testDuplicateAndImportDoNotReplaceEditsUntilDecided() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            let editing = lab.selectedID
            lab.duplicate()
            XCTAssertEqual(lab.pendingChange, .duplicate)
            XCTAssertEqual(lab.custom.count, 1)
            lab.cancelPendingChange()
            let shared = f.scratch.appendingPathComponent("shared.json")
            try Data("{}".utf8).write(to: shared)
            lab.importProfile(from: shared)
            XCTAssertEqual(lab.pendingChange, .importProfile(shared))
            XCTAssertEqual(lab.selectedID, editing)
            XCTAssertEqual(lab.draft.serial.baudRate, 19200)
        }
    }

    func testDeletingAsksFirstAndCancelLeavesTheFileAndDraft() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyCustomLab(f)
            let id = lab.selectedID
            lab.requestDelete()
            XCTAssertTrue(lab.isConfirmingDelete)
            XCTAssertTrue(FileManager.default.fileExists(atPath: profileFile(f, id).path))
            XCTAssertEqual(lab.selectedID, id)
            XCTAssertEqual(lab.draft.serial.baudRate, 19200)
            lab.cancelDelete()
            XCTAssertFalse(lab.isConfirmingDelete)
            XCTAssertTrue(FileManager.default.fileExists(atPath: profileFile(f, id).path))
        }
    }

    func testConfirmedDeleteRemovesOnlyThatProfileAndKeepsTheEventsCopy() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let id = lab.selectedID
            lab.useForEvent()
            lab.duplicate()
            let other = lab.selectedID
            lab.select(id)
            lab.requestDelete()
            lab.confirmDelete()
            XCTAssertFalse(lab.isConfirmingDelete)
            XCTAssertFalse(FileManager.default.fileExists(atPath: profileFile(f, id).path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: profileFile(f, other).path))
            XCTAssertEqual(try f.engine.timerSettings().profile?.id, id)
            XCTAssertTrue(lab.profiles.contains { $0.id == id })
        }
    }

    func testABuiltInCannotBeAskedToDelete() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.requestDelete()
            XCTAssertFalse(lab.isConfirmingDelete)
        }
    }

    private func laneCount(_ lab: TimerLabModel) -> Binding<String> {
        lab.intText("laneMap.laneCount", Bindable(lab).draft.laneMap.laneCount)
    }

    private func laneOffset(_ lab: TimerLabModel) -> Binding<String> {
        lab.intText("laneMap.offset", Bindable(lab).draft.laneMap.offset)
    }

    func testClearingARequiredNumberShowsAnErrorAndBlocksSaveAndUse() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let before = lab.draft.laneMap.laneCount
            let field = laneCount(lab)
            field.wrappedValue = ""
            XCTAssertEqual(field.wrappedValue, "")
            XCTAssertNotNil(lab.message(for: "laneMap.laneCount"))
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
            XCTAssertEqual(lab.useDisabledReason, fixFirst)
            XCTAssertEqual(lab.exportDisabledReason, fixFirst)
            XCTAssertEqual(lab.draft.laneMap.laneCount, before)
            field.wrappedValue = "4"
            XCTAssertNil(lab.message(for: "laneMap.laneCount"))
            XCTAssertEqual(lab.draft.laneMap.laneCount, 4)
            XCTAssertNil(lab.saveDisabledReason)
        }
    }

    func testNonNumericAndOverflowingTextIsKeptAndReported() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let field = laneCount(lab)
            for bad in ["abc", "99999999999999999999", "4x"] {
                field.wrappedValue = bad
                XCTAssertEqual(field.wrappedValue, bad)
                XCTAssertNotNil(lab.message(for: "laneMap.laneCount"), bad)
                XCTAssertNotNil(lab.saveDisabledReason, bad)
            }
            field.wrappedValue = "6"
            XCTAssertEqual(field.wrappedValue, "6")
            XCTAssertNil(lab.message(for: "laneMap.laneCount"))
            XCTAssertEqual(lab.draft.laneMap.laneCount, 6)
        }
    }

    func testTypingANegativeOffsetPassesThroughTheMinusSign() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let field = laneOffset(lab)
            field.wrappedValue = "-"
            XCTAssertEqual(field.wrappedValue, "-")
            XCTAssertNotNil(lab.saveDisabledReason)
            field.wrappedValue = "-1"
            XCTAssertNil(lab.message(for: "laneMap.offset"))
            XCTAssertEqual(lab.draft.laneMap.offset, -1)
            XCTAssertNil(lab.saveDisabledReason)
        }
    }

    func testOutOfRangeNumbersStillGetTheProfilesOwnMessage() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            laneCount(lab).wrappedValue = "40"
            XCTAssertEqual(lab.message(for: "laneMap.laneCount"), "Lane count must be between 1 and 16.")
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
        }
    }

    func testAnOptionalNumberMayBeBlankButNotGarbage() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let decimals = lab.optionalIntText(
                "rules[0].result.timeDecimals",
                Binding(
                    get: { lab.draft.rules[0].result?.timeDecimals },
                    set: { lab.draft.rules[0].result?.timeDecimals = $0 }))
            decimals.wrappedValue = "3"
            XCTAssertEqual(lab.draft.rules[0].result?.timeDecimals, 3)
            decimals.wrappedValue = ""
            XCTAssertNil(lab.draft.rules[0].result?.timeDecimals)
            XCTAssertNil(lab.message(for: "rules[0].result.timeDecimals"))
            decimals.wrappedValue = "x"
            XCTAssertEqual(decimals.wrappedValue, "x")
            XCTAssertNotNil(lab.message(for: "rules[0].result.timeDecimals"))
            XCTAssertNotNil(lab.saveDisabledReason)
        }
    }

    func testRejectedNoTimeTextStaysVisibleAndBlocksSave() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            lab.setNoTimeMilliseconds("abc")
            XCTAssertEqual(lab.noTimeMillisecondsText, "abc")
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
            lab.setNoTimeMilliseconds("5000")
            XCTAssertEqual(lab.noTimeMillisecondsText, "5000")
            XCTAssertNil(lab.saveDisabledReason)
        }
    }

    func testInvalidTextIsAnUnsavedChangeAndSelectingAProfileDropsIt() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let editing = lab.selectedID
            laneCount(lab).wrappedValue = "abc"
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertEqual(lab.pendingChange, .select(BuiltInTimerProfiles.dtx000.id))
            lab.discardAndContinue()
            lab.select(editing)
            XCTAssertNil(lab.message(for: "laneMap.laneCount"))
            XCTAssertEqual(laneCount(lab).wrappedValue, String(lab.draft.laneMap.laneCount))
        }
    }

    private func twoResultRules(_ lab: TimerLabModel) {
        lab.duplicate()
        lab.draft.rules.append(lab.draft.rules[0])
    }

    private func decimals(_ lab: TimerLabModel, _ index: Int) -> Binding<String> {
        lab.optionalIntText(
            "rules[\(index)].result.timeDecimals",
            Binding(
                get: { lab.draft.rules[index].result?.timeDecimals },
                set: { lab.draft.rules[index].result?.timeDecimals = $0 }))
    }

    func testRemovingARuleDropsItsRejectedTextAndUnblocksSave() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            twoResultRules(lab)
            decimals(lab, 1).wrappedValue = "x"
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
            lab.removeRule(at: 1)
            XCTAssertNil(lab.message(for: "rules[1].result.timeDecimals"))
            XCTAssertEqual(lab.saveDisabledReason, "Nothing has changed.")
        }
    }

    func testRemovingAnEarlierRuleMovesRejectedTextWithItsRule() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            twoResultRules(lab)
            lab.draft.rules[0].result?.timeDecimals = 2
            decimals(lab, 1).wrappedValue = "x"
            lab.removeRule(at: 0)
            XCTAssertEqual(decimals(lab, 0).wrappedValue, "x")
            XCTAssertNotNil(lab.message(for: "rules[0].result.timeDecimals"))
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
        }
    }

    func testRemovingTheRuleWithRejectedTextDoesNotBlameItsNeighbour() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            twoResultRules(lab)
            lab.draft.rules[1].result?.timeDecimals = 2
            decimals(lab, 0).wrappedValue = "x"
            lab.removeRule(at: 0)
            XCTAssertNil(lab.message(for: "rules[0].result.timeDecimals"))
            XCTAssertEqual(decimals(lab, 0).wrappedValue, "2")
        }
    }

    func testLeavingFixedLengthFramingDropsItsRejectedLength() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            lab.draft.framing.kind = .fixedLength
            lab.intText("framing.length", Bindable(lab).draft.framing.length).wrappedValue = "abc"
            XCTAssertEqual(lab.saveDisabledReason, fixFirst)
            lab.draft.framing.kind = .delimited
            XCTAssertNil(lab.message(for: "framing.length"))
            XCTAssertEqual(lab.saveDisabledReason, "Nothing has changed.")
            lab.draft.framing.kind = .fixedLength
            XCTAssertEqual(
                lab.intText("framing.length", Bindable(lab).draft.framing.length).wrappedValue,
                String(lab.draft.framing.length))
        }
    }
}

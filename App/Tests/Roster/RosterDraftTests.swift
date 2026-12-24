import DerbyCore
import XCTest

@testable import DerbyApp

final class RosterDraftTests: XCTestCase {
    private func valid() -> RosterDraft {
        var draft = RosterDraft(defaultLevel: LevelID(1))
        draft.racerName = "Pat"
        return draft
    }

    func testANewDraftStartsOfficialWoodWithTheDefaultLevel() {
        let draft = RosterDraft(defaultLevel: LevelID(2))
        XCTAssertNil(draft.entryID)
        XCTAssertEqual(draft.racerClass, .official)
        XCTAssertEqual(draft.bodyType, .wood)
        XCTAssertEqual(draft.levelID, LevelID(2))
        XCTAssertEqual(draft.inspection, Inspection.none)
        XCTAssertEqual(draft.carNumber, "")
    }

    func testLoadingAnEntryFillsEveryField() {
        let entry = Entry(
            id: EntryID(7), racerName: "Asher", carName: "Ridge", carNumber: 14,
            levelID: LevelID(2), class: .open, bodyType: .printed, checkedIn: true,
            weight: Weight(hundredths: 496), inspection: .failed)
        let draft = RosterDraft(entry: entry)
        XCTAssertEqual(draft.entryID, EntryID(7))
        XCTAssertEqual(draft.carNumber, "14")
        XCTAssertEqual(draft.racerName, "Asher")
        XCTAssertEqual(draft.carName, "Ridge")
        XCTAssertEqual(draft.levelID, LevelID(2))
        XCTAssertEqual(draft.racerClass, .open)
        XCTAssertEqual(draft.bodyType, .printed)
        XCTAssertEqual(draft.weight, "4.96")
        XCTAssertEqual(draft.inspection, .failed)
    }

    func testLoadingAnUnnumberedUnweighedEntryLeavesThoseFieldsBlank() {
        let draft = RosterDraft(entry: rosterEntry(1, number: nil))
        XCTAssertEqual(draft.carNumber, "")
        XCTAssertEqual(draft.weight, "")
    }

    func testBlankCarNumberMeansUnnumberedAndIsValid() {
        let draft = valid()
        XCTAssertEqual(draft.number, .unnumbered)
        XCTAssertNil(draft.problem)
    }

    func testCarNumbersMustBeWholePositiveNumbers() {
        for bad in ["0", "-3", "1.5", "abc", "1 2", "+4", "99999999999999999999"] {
            var draft = valid()
            draft.carNumber = bad
            XCTAssertEqual(draft.number, .invalid, bad)
            XCTAssertEqual(draft.problem, .invalidNumber, bad)
        }
        var draft = valid()
        draft.carNumber = " 14 "
        XCTAssertEqual(draft.number, .number(14))
    }

    func testANameIsRequiredAndWhitespaceDoesNotCount() {
        var draft = valid()
        draft.racerName = "   "
        XCTAssertEqual(draft.problem, .nameRequired)
    }

    func testOfficialNeedsALevelButOpenDoesNot() {
        var draft = valid()
        draft.levelID = nil
        XCTAssertEqual(draft.problem, .levelRequired)
        draft.racerClass = .open
        XCTAssertNil(draft.problem)
    }

    func testWeightMustParseWhenPresentAndMayBeBlank() {
        var draft = valid()
        draft.weight = ""
        XCTAssertNil(draft.problem)
        draft.weight = "4.9x"
        XCTAssertEqual(draft.problem, .invalidWeight)
        draft.weight = "4.96"
        XCTAssertNil(draft.problem)
        XCTAssertEqual(draft.weightValue, Weight(hundredths: 496))
    }

    func testOverLimitShowsAsSoonAsTheWeightIsTypedAndDoesNotBlockSaving() {
        var draft = valid()
        draft.weight = "5.01"
        XCTAssertEqual(draft.chip(weightLimit: rosterLimit), .overLimit)
        XCTAssertNil(draft.problem)
        draft.weight = "5.00"
        XCTAssertNotEqual(draft.chip(weightLimit: rosterLimit), .overLimit)
    }

    func testTheDraftChipAssumesTheCarIsPresentBecauseSavingChecksItIn() {
        var draft = valid()
        XCTAssertEqual(draft.chip(weightLimit: rosterLimit), .needsWeighIn)
        draft.weight = "4.90"
        XCTAssertEqual(draft.chip(weightLimit: rosterLimit), .needsInspection)
        draft.inspection = .failed
        XCTAssertEqual(draft.chip(weightLimit: rosterLimit), .failedInspection)
        draft.inspection = .passed
        XCTAssertEqual(draft.chip(weightLimit: rosterLimit), .ready)
    }

    func testProblemsAreReportedInCheckInOrder() {
        var draft = RosterDraft(defaultLevel: nil)
        draft.carNumber = "x"
        draft.weight = "x"
        XCTAssertEqual(draft.problem, .invalidNumber)
        draft.carNumber = ""
        XCTAssertEqual(draft.problem, .nameRequired)
        draft.racerName = "Pat"
        XCTAssertEqual(draft.problem, .levelRequired)
        draft.levelID = LevelID(1)
        XCTAssertEqual(draft.problem, .invalidWeight)
    }

    func testEveryProblemHasAReasonText() {
        for problem in RosterDraft.Problem.allCases { XCTAssertFalse(problem.reason.isEmpty) }
    }
}

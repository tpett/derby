import DerbyCore
import XCTest

@testable import DerbyApp

final class RosterListingTests: XCTestCase {
    private func rows(_ roster: [Entry], _ filter: RosterFilter = RosterFilter()) -> [RosterRow] {
        RosterListing.rows(roster: roster, levels: rosterLevels, weightLimit: rosterLimit, filter: filter)
    }

    private func numbers(_ rows: [RosterRow]) -> [String] { rows.map(\.numberText) }

    func testRowsAreOrderedByCarNumberWithUnnumberedCarsLastInEntryOrder() {
        let roster = [
            rosterEntry(1, number: nil), rosterEntry(2, number: 12), rosterEntry(3, number: nil),
            rosterEntry(4, number: 3),
        ]
        XCTAssertEqual(rows(roster).map(\.id), [EntryID(4), EntryID(2), EntryID(1), EntryID(3)])
    }

    func testAnUnnumberedCarShowsADashAndSaysItHasNoNumber() {
        let row = rows([rosterEntry(1, number: nil)])[0]
        XCTAssertEqual(row.numberText, "—")
        XCTAssertFalse(row.hasNumber)
        XCTAssertEqual(row.numberDescription, "No car number yet")
    }

    func testANumberedCarShowsItsNumber() {
        let row = rows([rosterEntry(1, number: 14)])[0]
        XCTAssertEqual(row.numberText, "14")
        XCTAssertTrue(row.hasNumber)
        XCTAssertEqual(row.numberDescription, "Car 14")
    }

    func testRemovedCarsAreHiddenButWithdrawnCarsStayListed() {
        let roster = [
            rosterEntry(1, number: 1, removed: true), rosterEntry(2, number: 2, withdrawn: true),
            rosterEntry(3, number: 3),
        ]
        let listed = rows(roster)
        XCTAssertEqual(listed.map(\.id), [EntryID(2), EntryID(3)])
        XCTAssertEqual(listed[0].chip, .withdrawn)
    }

    func testRowsCarryWeightTextAndADashWhenNotWeighed() {
        let roster = [
            rosterEntry(1, number: 1, checkedIn: true, weight: 496),
            rosterEntry(2, number: 2),
        ]
        XCTAssertEqual(rows(roster).map(\.weightText), ["4.96 oz", "—"])
    }

    func testTheChipFollowsTheSharedStatusRules() {
        let roster = [
            rosterEntry(1, number: 1),
            rosterEntry(2, number: 2, checkedIn: true),
            rosterEntry(3, number: 3, checkedIn: true, weight: 504),
            rosterEntry(4, number: 4, checkedIn: true, weight: 490),
            rosterEntry(5, number: 5, checkedIn: true, weight: 490, inspection: .failed),
            rosterEntry(6, number: 6, checkedIn: true, weight: 490, inspection: .passed),
        ]
        XCTAssertEqual(
            rows(roster).map(\.chip),
            [.notHere, .needsWeighIn, .overLimit, .needsInspection, .failedInspection, .ready])
    }

    func testTheRowActionIsCheckInThenWeighThenEdit() {
        let roster = [
            rosterEntry(1, number: 1),
            rosterEntry(2, number: 2, checkedIn: true),
            rosterEntry(3, number: 3, checkedIn: true, weight: 490, inspection: .passed),
            rosterEntry(4, number: 4, withdrawn: true),
        ]
        XCTAssertEqual(rows(roster).map(\.action), [.checkIn, .weigh, .edit, .edit])
    }

    func testTheLevelColumnNamesTheLevelAndMarksOpenCars() {
        let roster = [
            rosterEntry(1, number: 1, level: 2),
            rosterEntry(2, number: 2, level: nil, class: .open),
            rosterEntry(3, number: 3, level: 1, class: .open),
        ]
        XCTAssertEqual(rows(roster).map(\.levelText), ["Hawks", "Open", "Foxes · Open"])
    }

    func testSearchMatchesRacerNameCarNameAndNumberIgnoringCase() {
        let roster = [
            rosterEntry(1, number: 14, racer: "Asher W.", car: "Ridge Runner"),
            rosterEntry(2, number: 21, racer: "Rowan B.", car: "Trail Blazer"),
        ]
        XCTAssertEqual(numbers(rows(roster, RosterFilter(search: "asher"))), ["14"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(search: "BLAZER"))), ["21"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(search: "21"))), ["21"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(search: "  asher  "))), ["14"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(search: "zzz"))), [])
    }

    func testSearchNeverMatchesAnUnnumberedCarByNumber() {
        let roster = [rosterEntry(1, number: nil, racer: "Pat")]
        XCTAssertEqual(rows(roster, RosterFilter(search: "—")).count, 0)
        XCTAssertEqual(rows(roster, RosterFilter(search: "pat")).count, 1)
    }

    func testStatusFilterNeedsWeighInAndNotHere() {
        let roster = [
            rosterEntry(1, number: 1),
            rosterEntry(2, number: 2, checkedIn: true),
            rosterEntry(3, number: 3, checkedIn: true, weight: 490),
        ]
        XCTAssertEqual(numbers(rows(roster, RosterFilter(status: .needsWeighIn))), ["2"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(status: .notHere))), ["1"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(status: .all))), ["1", "2", "3"])
    }

    func testLevelFilterKeepsOnlyThatLevel() {
        let roster = [
            rosterEntry(1, number: 1, level: 1), rosterEntry(2, number: 2, level: 2),
            rosterEntry(3, number: 3, level: nil, class: .open),
        ]
        XCTAssertEqual(numbers(rows(roster, RosterFilter(level: .level(LevelID(2))))), ["2"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(level: .all))), ["1", "2", "3"])
    }

    func testClassFilterSeparatesOfficialFromOpen() {
        let roster = [
            rosterEntry(1, number: 1), rosterEntry(2, number: 2, level: nil, class: .open),
        ]
        XCTAssertEqual(numbers(rows(roster, RosterFilter(racerClass: .official))), ["1"])
        XCTAssertEqual(numbers(rows(roster, RosterFilter(racerClass: .open))), ["2"])
    }

    func testFiltersCombineAndInputOrderDoesNotMatter() {
        let roster = [
            rosterEntry(1, number: 1, racer: "Ann", level: 1, checkedIn: true),
            rosterEntry(2, number: 2, racer: "Ann", level: 2, checkedIn: true),
            rosterEntry(3, number: 3, racer: "Bob", level: 2, checkedIn: true),
        ]
        let filter = RosterFilter(
            search: "ann", status: .needsWeighIn, level: .level(LevelID(2)), racerClass: .official)
        XCTAssertEqual(numbers(rows(roster, filter)), ["2"])
        XCTAssertEqual(rows(roster.reversed(), filter), rows(roster, filter))
    }

    func testNoFilterOnAnEmptyRosterListsNothing() {
        XCTAssertEqual(rows([]), [])
    }

    func testAnOverrideInEffectIsFlaggedBesideTheFactualChip() {
        var failed = rosterEntry(1, number: 1, checkedIn: true, weight: 490, inspection: .failed)
        failed.overrideReady = true
        var ready = rosterEntry(2, number: 2, checkedIn: true, weight: 490, inspection: .passed)
        ready.overrideReady = true
        let listed = rows([failed, ready, rosterEntry(3, number: 3)])
        XCTAssertEqual(listed.map(\.isOverridden), [true, false, false])
        XCTAssertEqual(listed[0].chip, .failedInspection)
    }
}

import DerbyCore
import XCTest

@testable import DerbyApp

final class LaneInputTests: XCTestCase {
    private let roster = [
        rosterEntry(1, number: 11, racer: "Ada"),
        rosterEntry(2, number: 12, racer: "Bo"),
        rosterEntry(3, number: 13, racer: "Cy", withdrawn: true),
        rosterEntry(4, number: 14, racer: "Di", removed: true),
        rosterEntry(5, number: nil, racer: "Ed"),
    ]

    func testBlankLanesAreAllowedAndCarsResolveByNumber() {
        let inputs = LaneInputs.resolve(["11", "", " 12 ", ""], roster: roster)
        XCTAssertEqual(
            inputs.slots,
            [.car(EntryID(1), name: "Ada"), .empty, .car(EntryID(2), name: "Bo"), .empty])
        XCTAssertEqual(inputs.lanes, [EntryID(1), nil, EntryID(2), nil])
        XCTAssertNil(inputs.blocker)
    }

    func testAHashPrefixIsAccepted() {
        XCTAssertEqual(LaneInputs.resolve(["#11"], roster: roster).lanes, [EntryID(1)])
    }

    func testAnAllBlankHeatIsBlocked() {
        for count in 1...4 {
            let inputs = LaneInputs.resolve(Array(repeating: " ", count: count), roster: roster)
            XCTAssertEqual(inputs.blocker, "Enter at least one car number.", "\(count) lanes")
            XCTAssertEqual(inputs.lanes, [EntryID?](repeating: nil, count: count))
        }
    }

    func testBadNumbersAreFlaggedPerLaneAndBlock() {
        for text in ["abc", "0", "-3", "1.5", "99999999999999999999", "1 2"] {
            let inputs = LaneInputs.resolve(["11", text], roster: roster)
            XCTAssertEqual(inputs.slots[1], .problem("Enter a car number."), text)
            XCTAssertEqual(inputs.blocker, "Enter a car number.", text)
        }
    }

    func testUnknownRemovedAndUnnumberedCarsAreNotFound() {
        for text in ["99", "14"] {
            let inputs = LaneInputs.resolve([text], roster: roster)
            XCTAssertEqual(inputs.slots, [.problem("No car has that number.")], text)
        }
    }

    func testAWithdrawnCarIsRefusedUnlessItAlreadyHoldsALane() {
        XCTAssertEqual(
            LaneInputs.resolve(["13"], roster: roster).slots, [.problem("That car is withdrawn.")])
        XCTAssertEqual(
            LaneInputs.resolve(["13"], roster: roster, keeping: [EntryID(3)]).lanes, [EntryID(3)])
    }

    func testARepeatedCarIsFlaggedOnItsSecondLaneOnly() {
        let inputs = LaneInputs.resolve(["11", "12", "11", ""], roster: roster)
        XCTAssertEqual(inputs.slots[0], .car(EntryID(1), name: "Ada"))
        XCTAssertEqual(inputs.slots[2], .problem("That car is already in this heat."))
        XCTAssertEqual(inputs.lanes[2], nil)
        XCTAssertEqual(inputs.blocker, "That car is already in this heat.")
    }

    func testResultDoesNotDependOnRosterOrder() {
        let texts = ["12", "11", "", "13"]
        XCTAssertEqual(
            LaneInputs.resolve(texts, roster: roster),
            LaneInputs.resolve(texts, roster: roster.reversed()))
    }

    func testFixedLanesKeepTheirCarWhateverTheirTextAndCountAsPlaced() {
        let inputs = LaneInputs.resolve(
            ["", "12", "11"], roster: roster, fixed: [0: EntryID(5), 2: EntryID(1)])
        XCTAssertEqual(inputs.slots[0], .car(EntryID(5), name: "Ed"))
        XCTAssertEqual(inputs.slots[1], .car(EntryID(2), name: "Bo"))
        XCTAssertEqual(inputs.slots[2], .car(EntryID(1), name: "Ada"))
        let clash = LaneInputs.resolve(["11", ""], roster: roster, fixed: [1: EntryID(1)])
        XCTAssertEqual(clash.slots[0], .problem(LaneInputs.repeated))
        XCTAssertEqual(clash.lanes, [nil, EntryID(1)])
    }
}

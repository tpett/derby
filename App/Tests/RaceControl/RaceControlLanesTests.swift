import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class RaceControlLanesTests: XCTestCase {
    private func entry(
        _ id: Int64, number: Int?, car: String = "Car", withdrawn: Bool = false, removed: Bool = false
    ) -> Entry {
        Entry(
            id: EntryID(id), racerName: "Racer \(id)", carName: car, carNumber: number,
            levelID: LevelID(1), class: .official, bodyType: .wood,
            withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
            removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
    }

    private func rows(
        _ lineup: [EntryID?], laneCount: Int = 4, entries: [Entry],
        pending: [Int: LaneDraft] = [:], drafts: [Int: LaneDraft] = [:]
    ) -> [RaceControlLane] {
        RaceControlLanes.rows(
            lineup: lineup, laneCount: laneCount,
            entries: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) }),
            pending: pending, drafts: drafts)
    }

    private var four: [Entry] { (1...4).map { entry(Int64($0), number: $0 * 10) } }
    private var lineup: [EntryID?] { (1...4).map { EntryID(Int64($0)) } }

    func testEveryLaneOfTheTrackGetsARowEvenWhenTheLineupIsShort() {
        let result = rows([EntryID(1)], laneCount: 3, entries: four)
        XCTAssertEqual(result.map(\.lane), [1, 2, 3])
        XCTAssertEqual(result[0].occupant, .car(LaneCar(number: "#10", racer: "Racer 1", name: "Car")))
        XCTAssertEqual(result[1].occupant, .empty)
        XCTAssertFalse(result[1].isEditable)
    }

    func testALineupLongerThanTheTrackStillShowsItsCars() {
        XCTAssertEqual(rows(lineup, laneCount: 2, entries: four).count, 4)
    }

    func testACarWithoutANumberIsNamedAsSuch() {
        let result = rows([EntryID(7)], entries: [entry(7, number: nil)])
        XCTAssertEqual(
            result[0].occupant, .car(LaneCar(number: "No number", racer: "Racer 7", name: "Car")))
    }

    func testAnUnnumberedCarIsIdentifiedByItsCarName() {
        let result = rows([EntryID(7)], entries: [entry(7, number: nil, car: "Blue Streak")])
        guard case .car(let car) = result[0].occupant else { return XCTFail("lane is not a car") }
        XCTAssertEqual(car.title, "No number · Blue Streak")
        XCTAssertEqual(car.spokenLabel, "No number, Blue Streak, racer Racer 7")
    }

    func testANumberedCarShowsItsNumberBeforeItsName() {
        let result = rows([EntryID(1)], entries: [entry(1, number: 12, car: "Sasquatch Express")])
        guard case .car(let car) = result[0].occupant else { return XCTFail("lane is not a car") }
        XCTAssertEqual(car.title, "#12 · Sasquatch Express")
    }

    func testACarWithABlankNameIsIdentifiedByNumberAlone() {
        let result = rows([EntryID(1)], entries: [entry(1, number: 12, car: "  ")])
        guard case .car(let car) = result[0].occupant else { return XCTFail("lane is not a car") }
        XCTAssertEqual(car.title, "#12")
        XCTAssertEqual(car.spokenLabel, "#12, racer Racer 1")
    }

    func testWithdrawnAndRemovedCarsHoldTheirLaneButTakeNoTime() {
        let entries = [entry(1, number: 1, withdrawn: true), entry(2, number: 2, removed: true)]
        let result = rows([EntryID(1), EntryID(2)], entries: entries)
        XCTAssertEqual(result[0].occupant, .absent(reason: "Withdrawn"))
        XCTAssertEqual(result[1].occupant, .absent(reason: "Removed"))
        XCTAssertFalse(result[0].isEditable)
        XCTAssertEqual(RaceControlLanes.acceptBlocker(result), "No car is in this heat.")
    }

    func testAWithdrawnCarDoesNotBlockTheOthersFromBeingAccepted() {
        let entries = [entry(1, number: 1, withdrawn: true), entry(2, number: 2)]
        let drafts = [2: LaneDraft(time: "3.2")]
        let result = rows([EntryID(1), EntryID(2)], entries: entries, drafts: drafts)
        XCTAssertNil(RaceControlLanes.acceptBlocker(result))
    }

    func testPendingResultFillsLanesAndDraftsOverrideIt() {
        let pending: [Int: LaneDraft] = [
            1: LaneDraft(time: "3.100"), 2: LaneDraft(time: "3.200"),
        ]
        let drafts = [2: LaneDraft(time: "3.5")]
        let result = rows(lineup, entries: four, pending: pending, drafts: drafts)
        XCTAssertEqual(result.map(\.time), ["3.100", "3.5", "", ""])
    }

    func testPlacesFollowTheTypedTimesAndRecomputeWhenOneChanges() {
        var drafts = [
            1: LaneDraft(time: "3.4"), 2: LaneDraft(time: "3.1"), 3: LaneDraft(time: "3.2"),
            4: LaneDraft(time: "3.3"),
        ]
        XCTAssertEqual(rows(lineup, entries: four, drafts: drafts).map(\.place), [4, 1, 2, 3])
        drafts[1] = LaneDraft(time: "3.0")
        XCTAssertEqual(rows(lineup, entries: four, drafts: drafts).map(\.place), [1, 2, 3, 4])
    }

    func testEqualTimesShareAPlaceAndTheNextIsSkipped() {
        let drafts = [
            1: LaneDraft(time: "3.1"), 2: LaneDraft(time: "3.10"), 3: LaneDraft(time: "3.3"),
        ]
        XCTAssertEqual(
            rows(lineup, entries: four, drafts: drafts).map(\.place), [1, 1, 3, nil])
    }

    func testUnfinishedAndUnparseableLanesHaveNoPlace() {
        let drafts = [
            1: LaneDraft(time: "3.1"), 2: LaneDraft(time: "", outcome: .dnf),
            3: LaneDraft(time: "fast"), 4: LaneDraft(time: "", outcome: .jumpedRail),
        ]
        XCTAssertEqual(rows(lineup, entries: four, drafts: drafts).map(\.place), [1, nil, nil, nil])
    }

    func testAcceptNeedsEveryCarToHaveATimeOrAnUnfinishedOutcome() {
        var drafts = [1: LaneDraft(time: "3.1"), 2: LaneDraft(time: "3.2"), 3: LaneDraft(time: "3.3")]
        let blocked = rows(lineup, entries: four, drafts: drafts)
        XCTAssertEqual(
            RaceControlLanes.acceptBlocker(blocked), "Lane 4: enter a time or mark the car unfinished.")
        drafts[4] = LaneDraft(time: "", outcome: .disabled)
        XCTAssertNil(RaceControlLanes.acceptBlocker(rows(lineup, entries: four, drafts: drafts)))
    }

    func testAnInvalidTimeOrATimeOnAnUnfinishedCarBlocksAccept() {
        let base = [1: LaneDraft(time: "3.1"), 2: LaneDraft(time: "3.2"), 3: LaneDraft(time: "3.3")]
        var drafts = base
        drafts[4] = LaneDraft(time: "0")
        XCTAssertEqual(
            RaceControlLanes.acceptBlocker(rows(lineup, entries: four, drafts: drafts)),
            "Lane 4: enter a time such as 3.1234.")
        drafts[4] = LaneDraft(time: "3.4", outcome: .dnf)
        XCTAssertEqual(
            RaceControlLanes.acceptBlocker(rows(lineup, entries: four, drafts: drafts)),
            "Lane 4: an unfinished car has no time.")
    }

    func testAHeatWithNoCarAtAllCannotBeAccepted() {
        XCTAssertEqual(
            RaceControlLanes.acceptBlocker(rows([nil, nil], laneCount: 2, entries: [])),
            "No car is in this heat.")
    }

    func testTheLanesToTypeAreOnlyTheOccupiedOnes() {
        let entries = [entry(1, number: 1), entry(2, number: 2, withdrawn: true)]
        let drafts = [1: LaneDraft(time: "3.1")]
        let result = rows([EntryID(1), EntryID(2)], laneCount: 3, entries: entries, drafts: drafts)
        XCTAssertEqual(
            RaceControlLanes.typed(result),
            [TypedLaneResult(lane: 1, time: "3.1", outcome: .finished)])
    }
}

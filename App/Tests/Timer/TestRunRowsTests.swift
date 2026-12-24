import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

final class TestRunRowsTests: XCTestCase {
    private func result(_ sensor: Int, _ time: Int?, place: Int? = nil) -> DerbyTimer.LaneResult {
        DerbyTimer.LaneResult(lane: sensor, time: time, place: place)
    }

    func testNothingReceivedShowsEveryLaneWaiting() {
        for count in 2...4 {
            let rows = TestRunRows.make(
                results: [], mapping: TimerLaneMapping(laneCount: count), laneCount: count)
            XCTAssertEqual(rows.map(\.lane), Array(1...count))
            XCTAssertEqual(Set(rows.map(\.timeText)), ["Waiting"])
        }
    }

    func testEachLaneShowsTheTimeOfItsMappedSensor() throws {
        let mapping = try XCTUnwrap(TimerLaneMapping(laneCount: 4).assigning(sensor: 3, toLane: 1))
        let rows = TestRunRows.make(
            results: [result(1, 3_100_000, place: 2), result(3, 3_000_000, place: 1)],
            mapping: mapping, laneCount: 4)
        XCTAssertEqual(rows.map(\.sensor), [3, 2, 1, 4])
        XCTAssertEqual(rows.map(\.timeText), ["3.000", "Waiting", "3.100", "Waiting"])
        XCTAssertEqual(rows.map(\.place), [1, nil, 2, nil])
    }

    func testTheOrderOfTheResultsDoesNotMatter() {
        let results = [result(1, 3_100_000), result(2, 3_200_000), result(3, nil)]
        let mapping = TimerLaneMapping(laneCount: 4)
        XCTAssertEqual(
            TestRunRows.make(results: results, mapping: mapping, laneCount: 4),
            TestRunRows.make(results: results.reversed(), mapping: mapping, laneCount: 4))
    }

    func testASensorThatReportedNoTimeIsMarked() {
        let rows = TestRunRows.make(
            results: [result(2, nil, place: 3)], mapping: TimerLaneMapping(laneCount: 2), laneCount: 2)
        XCTAssertEqual(rows.map(\.timeText), ["Waiting", "No time"])
        XCTAssertEqual(rows[1].place, 3)
    }

    func testASensorNoLaneUsesIsListedAfterTheLanes() {
        let rows = TestRunRows.make(
            results: [result(7, 3_000_000)], mapping: TimerLaneMapping(laneCount: 3), laneCount: 3)
        XCTAssertEqual(rows.count, 4)
        XCTAssertNil(rows[3].lane)
        XCTAssertEqual(rows[3].sensor, 7)
        XCTAssertEqual(rows[3].timeText, "3.000")
        XCTAssertEqual(rows[3].label, "Sensor 7 (no lane)")
    }

    func testTheFirstResultForASensorWins() {
        let rows = TestRunRows.make(
            results: [result(1, 3_000_000), result(1, 4_000_000)],
            mapping: TimerLaneMapping(laneCount: 2), laneCount: 2)
        XCTAssertEqual(rows[0].timeText, "3.000")
    }

    func testRowsFollowTheLaneCountEvenWhenTheMappingIsShorter() {
        let rows = TestRunRows.make(
            results: [], mapping: TimerLaneMapping(laneCount: 2), laneCount: 4)
        XCTAssertEqual(rows.map(\.sensor), [1, 2, nil, nil])
    }
}

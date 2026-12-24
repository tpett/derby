import DerbyCore
import XCTest

@testable import DerbyApp

final class PodiumStepsTests: XCTestCase {
    private let entries = [car(1, number: 12), car(2), car(3), car(4)]

    private func steps(
        _ times: [Int64: [Int]], awards: Int = 3, entries: [Entry]? = nil
    ) -> [PodiumStep] {
        let all = entries ?? self.entries
        return PodiumModel.steps(
            standings: standings(entries: all, laneTimesUs: times, awardsPerLevel: awards),
            entries: all, awardsPerLevel: awards)
    }

    func testOneStepPerAwardPlaceBestFirst() {
        let result = steps([
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_200_000, 3_200_000], 4: [3_300_000, 3_300_000],
        ])
        XCTAssertEqual(result.map(\.place), [1, 2, 3])
        XCTAssertEqual(result.map { $0.cars.map(\.entry.rawValue) }, [[1], [2], [3]])
    }

    func testAwardsPerLevelLimitsSteps() {
        let times: [Int64: [Int]] = [
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_200_000, 3_200_000],
        ]
        XCTAssertEqual(steps(times, awards: 2).map(\.place), [1, 2])
        XCTAssertEqual(steps(times, awards: 1).map(\.place), [1])
        XCTAssertEqual(steps(times, awards: 0), [])
    }

    func testFewerRankedCarsShowOnlyThoseSteps() {
        XCTAssertEqual(steps([1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]]).map(\.place), [1, 2])
        XCTAssertEqual(steps([1: [3_000_000, 3_000_000]]).map(\.place), [1])
        XCTAssertEqual(steps([:]), [])
    }

    func testTiedCarsShareOneStepAndSkipTheNextPlace() {
        let result = steps([
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000], 4: [3_300_000, 3_300_000],
        ])
        XCTAssertEqual(result.map(\.place), [1, 2])
        XCTAssertEqual(result[1].cars.map(\.entry.rawValue), [2, 3])
    }

    func testCarsStillMissingALaneAreNotOnThePodium() {
        let result = steps([1: [3_000_000, 3_000_000], 2: [3_100_000]])
        XCTAssertEqual(result.map { $0.cars.map(\.entry.rawValue) }, [[1]])
    }

    func testWithdrawnCarsAreNotOnThePodium() {
        var withdrawn = car(1)
        withdrawn.withdrawnAt = Date(timeIntervalSince1970: 0)
        let result = steps(
            [1: [2_000_000, 2_000_000], 2: [3_100_000, 3_100_000]], entries: [withdrawn, car(2)])
        XCTAssertEqual(result.map { $0.cars.map(\.entry.rawValue) }, [[2]])
    }

    func testInputOrderDoesNotChangeTheSteps() {
        let times: [Int64: [Int]] = [
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000],
        ]
        XCTAssertEqual(steps(times), steps(times, entries: entries.reversed()))
    }

    func testCardCarriesNumberNameAndAverage() {
        let result = steps([1: [3_056_100, 3_056_100]])
        XCTAssertEqual(result[0].cars[0].racerName, "Racer 1")
        XCTAssertEqual(result[0].cars[0].caption, "Car 12 · Car 1 name")
        XCTAssertEqual(result[0].cars[0].averageText, "3.0561")
    }

    func testUnnumberedCarCaptionHasNoNumber() {
        let result = steps([2: [3_000_000, 3_000_000]])
        XCTAssertEqual(result[0].cars[0].caption, "Car 2 name")
    }

    func testAverageKeepsFourDecimalsAndLeadingZero() {
        XCTAssertEqual(AverageText.format(Average(hundredMicros: 30_000)), "3.0000")
        XCTAssertEqual(AverageText.format(Average(hundredMicros: 5)), "0.0005")
        XCTAssertEqual(AverageText.format(Average(hundredMicros: 123_456)), "12.3456")
    }

    func testOpenClassPodium() {
        let open = [car(7, racerClass: .open), car(8, racerClass: .open)]
        let result = PodiumModel.steps(
            standings: standings(
                .open, entries: open, laneTimesUs: [7: [3_000_000, 3_000_000], 8: [2_900_000, 2_900_000]]),
            entries: open, awardsPerLevel: 3)
        XCTAssertEqual(result.map { $0.cars.map(\.entry.rawValue) }, [[8], [7]])
    }
}

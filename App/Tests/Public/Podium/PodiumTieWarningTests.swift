import DerbyCore
import XCTest

@testable import DerbyApp

final class PodiumTieWarningTests: XCTestCase {
    private let entries = [car(1), car(2), car(3), car(4)]

    private func warning(_ times: [Int64: [Int]], awards: Int = 3) -> PodiumTieWarning? {
        PodiumTieWarning.check(
            standings: standings(entries: entries, laneTimesUs: times, awardsPerLevel: awards),
            awardsPerLevel: awards)
    }

    func testNoTieMeansNoWarning() {
        XCTAssertNil(warning([1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]]))
    }

    func testTieInsideThePodiumWarns() {
        let result = warning([1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000]])
        XCTAssertEqual(result?.ties.map(\.place), [2])
        XCTAssertEqual(result?.ties.first?.entries.map(\.rawValue), [2, 3])
    }

    func testTieBelowThePodiumDoesNotWarn() {
        let times: [Int64: [Int]] = [
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_200_000, 3_200_000], 4: [3_200_000, 3_200_000],
        ]
        XCTAssertNil(warning(times, awards: 3))
        XCTAssertNil(warning(times, awards: 2))
    }

    func testTieAtTheLastAwardPlaceWarns() {
        let times: [Int64: [Int]] = [
            1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_200_000, 3_200_000], 4: [3_200_000, 3_200_000],
        ]
        XCTAssertEqual(warning(times, awards: 4)?.ties.map(\.place), [3])
    }

    func testMessageNamesPlaceAndCarCount() {
        let result = warning([1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000]])
        XCTAssertEqual(
            result?.message,
            "Unresolved tie for 1st place between 2 cars. Build a run-off first, or show the podium as is.")
    }

    func testMessageListsEveryTie() {
        let times: [Int64: [Int]] = [
            1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000], 3: [3_200_000, 3_200_000], 4: [3_200_000, 3_200_000],
        ]
        let result = warning(times, awards: 4)
        XCTAssertEqual(result?.ties.map(\.place), [1, 3])
        XCTAssertEqual(
            result?.message,
            "Unresolved tie for 1st place between 2 cars. Unresolved tie for 3rd place between 2 cars. Build a run-off first, or show the podium as is."
        )
    }

    func testOrdinalSuffixes() {
        XCTAssertEqual(
            [1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 101, 111].map(PodiumTieWarning.ordinal),
            [
                "1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd", "101st", "111th",
            ])
    }
}

import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class BallotPaginatorTests: XCTestCase {
    private func woodCars(_ count: Int, level: Int64 = 1) -> [Entry] {
        (0..<count).map { ballotCar(Int64($0 + 1) + level * 1000, number: $0 + 1, level: level) }
    }

    func testPageCountIsJudgesTimesGroupsTimesCarPages() {
        let size = BallotPaginator.carsPerPage
        for judges in 1...4 {
            for (cars, carPages) in [(1, 1), (size, 1), (size + 1, 2), (2 * size + 1, 3)] {
                let roster = woodCars(cars) + woodCars(1, level: 2)
                let pages = ballotPages(roster, judges: judges)
                XCTAssertEqual(pages.count, judges * (carPages + 1), "\(judges) judges, \(cars) cars")
                XCTAssertEqual(pages.map(\.number), Array(1...pages.count))
                XCTAssertTrue(pages.allSatisfy { $0.count == pages.count })
            }
        }
    }

    func testEachJudgeGetsEveryGroupAndTheSameCars() {
        let roster = woodCars(3) + woodCars(2, level: 2)
        let pages = ballotPages(roster, judges: 3)
        XCTAssertEqual(pages.map(\.judge), ["Judge 1", "Judge 1", "Judge 2", "Judge 2", "Judge 3", "Judge 3"])
        XCTAssertEqual(
            Set(pages.map(\.groupLabel)), ["Foxes, Wood Block", "Hawks, Wood Block"])
        for judge in ballotJudges(3).map(\.name) {
            let mine = pages.filter { $0.judge == judge }
            XCTAssertEqual(mine.map(\.cars.count), [3, 2])
        }
    }

    func testEveryPageNamesTheJudgeAndListsEveryAwardOfItsGroup() {
        let pages = ballotPages(woodCars(2), judges: 2)
        for page in pages {
            XCTAssertEqual(
                page.awards,
                ["Most Creative", "Most Patriotic", "Most Realistic", "Most Trail Life-Like"])
            XCTAssertFalse(page.judge.isEmpty)
        }
    }

    func testCarsAreOrderedByNumberUnnumberedLastThenByEntry() {
        let roster = [
            ballotCar(5, number: nil), ballotCar(4, number: 20), ballotCar(3, number: nil),
            ballotCar(2, number: 3), ballotCar(1, number: 20),
        ]
        let cars = ballotPages(roster, judges: 1)[0].cars
        XCTAssertEqual(cars.map(\.number), ["3", "20", "20", "", ""])
        XCTAssertEqual(cars.map(\.racerName), ["Racer 2", "Racer 1", "Racer 4", "Racer 3", "Racer 5"])
    }

    func testWithdrawnAndRemovedOfficialCarsAreStillListedButOpenCarsAreNot() {
        let roster = [
            ballotCar(1, number: 1), ballotCar(2, number: 2, withdrawn: true),
            ballotCar(3, number: 3, removed: true),
            ballotCar(4, number: 4, class: .open),
        ]
        let cars = ballotPages(roster, judges: 1)[0].cars
        XCTAssertEqual(cars.map(\.number), ["1", "2", "3"])
    }

    func testMergingLevelsAndBodyTypesCollapsesTheGroups() {
        let roster = woodCars(2) + woodCars(2, level: 2) + [ballotCar(9, number: 9, body: .printed)]
        let split = ballotPages(roster, judges: 1)
        XCTAssertEqual(split.count, 3)
        let merged = ballotPages(roster, judges: 1, mergeLevels: true, mergeBodyTypes: true)
        XCTAssertEqual(merged.map(\.groupLabel), ["All levels, All body types"])
        XCTAssertEqual(merged[0].cars.count, 5)
    }

    func testOverflowPagesSplitTheCarsAndRecordTheirPartOfTheGroup() {
        let size = BallotPaginator.carsPerPage
        let pages = ballotPages(woodCars(size + 3), judges: 1)
        XCTAssertEqual(pages.map(\.cars.count), [size, 3])
        XCTAssertEqual(pages.map(\.part), [1, 2])
        XCTAssertTrue(pages.allSatisfy { $0.parts == 2 })
        XCTAssertEqual(pages.flatMap(\.cars).map(\.number), (1...(size + 3)).map(String.init))
    }

    func testNoJudgesOrNoAwardsProducesNoPagesAndABlocker() {
        let roster = woodCars(2)
        XCTAssertTrue(ballotPages(roster, judges: 0).isEmpty)
        XCTAssertEqual(
            BallotPaginator.blocker(judges: [], report: ballotReport(roster, judges: 0)),
            "Add a judge to print ballots.")
        XCTAssertTrue(ballotPages([], judges: 3).isEmpty)
        XCTAssertEqual(
            BallotPaginator.blocker(judges: ballotJudges(3), report: ballotReport([], judges: 3)),
            "No design awards yet. Awards appear once an Official car is in an enabled level.")
        XCTAssertNil(
            BallotPaginator.blocker(judges: ballotJudges(1), report: ballotReport(roster, judges: 1)))
    }

    func testPageCarriesTheEventTitleUnchanged() {
        XCTAssertEqual(ballotPages(woodCars(1), judges: 1, title: "Pack 12 Derby")[0].title, "Pack 12 Derby")
    }
}

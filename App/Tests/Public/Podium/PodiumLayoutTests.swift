import XCTest

@testable import DerbyApp

final class PodiumLayoutTests: XCTestCase {
    private func steps(_ places: [Int]) -> [PodiumStep] {
        places.map { PodiumStep(place: $0, cars: []) }
    }

    func testWinnerStandsInTheMiddleOfThree() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1, 2, 3])).map(\.place), [2, 1, 3])
    }

    func testTwoStepsPutTheRunnerUpBesideTheWinner() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1, 2])).map(\.place), [2, 1])
    }

    func testOneStepAndNoSteps() {
        XCTAssertEqual(PodiumLayout.displayOrder(steps([1])).map(\.place), [1])
        XCTAssertEqual(PodiumLayout.displayOrder([]), [])
    }

    func testLowerPlacesGetShorterPedestals() {
        let heights = (1...4).map(PodiumLayout.pedestalHeight)
        XCTAssertEqual(heights, heights.sorted(by: >))
        XCTAssertEqual(Set(heights.prefix(3)).count, 3)
    }

    func testWinnerNameIsLargerThanOtherNames() {
        XCTAssertEqual(PodiumLayout.nameSize(place: 1), NameSize.podiumWinner)
        XCTAssertEqual(PodiumLayout.nameSize(place: 2), NameSize.podium)
        XCTAssertEqual(PodiumLayout.nameSize(place: 3), NameSize.podium)
    }

    func testNamesRespectTheProjectorMinimum() {
        XCTAssertTrue((1...4).allSatisfy { PodiumLayout.nameSize(place: $0) >= PublicFit.minimumNameSize })
    }
}

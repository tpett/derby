import DerbyCore
import XCTest

@testable import DerbyApp

final class PodiumRevealTests: XCTestCase {
    private func steps(_ places: [Int], cars: [Int: [Int64]] = [:]) -> [PodiumStep] {
        places.map { place in
            PodiumStep(
                place: place,
                cars: (cars[place] ?? [Int64(place) * 10]).map {
                    PodiumCar(entry: EntryID($0), racerName: "R", carNumber: nil, carName: "C", averageText: nil)
                })
        }
    }

    private func reveal(_ places: [Int], cars: [Int: [Int64]] = [:], group: PodiumGroup = .level(hawksLevel))
        -> PodiumReveal
    {
        PodiumReveal(group: group, steps: steps(places, cars: cars))
    }

    func testRevealsLastPlaceFirst() {
        var reveal = reveal([1, 2, 3])
        XCTAssertEqual(reveal.visiblePlaces, [])
        XCTAssertTrue(reveal.revealNext())
        XCTAssertEqual(reveal.visiblePlaces, [3])
        XCTAssertTrue(reveal.revealNext())
        XCTAssertEqual(reveal.visiblePlaces, [2, 3])
        XCTAssertTrue(reveal.revealNext())
        XCTAssertEqual(reveal.visiblePlaces, [1, 2, 3])
        XCTAssertTrue(reveal.isComplete)
    }

    func testRevealPastTheEndDoesNothing() {
        var reveal = reveal([1])
        XCTAssertTrue(reveal.revealNext())
        XCTAssertFalse(reveal.revealNext())
        XCTAssertEqual(reveal.visiblePlaces, [1])
    }

    func testRevealOrderIgnoresInputOrderAndDuplicates() {
        var reveal = reveal([2, 1, 2])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [2])
        XCTAssertEqual(reveal.remaining, 1)
    }

    func testSkippedPlaceNumbersRevealInDescendingOrder() {
        var reveal = reveal([1, 2, 4])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [4])
    }

    func testEmptyPodiumIsCompleteAndRevealsNothing() {
        var reveal = reveal([])
        XCTAssertTrue(reveal.isComplete)
        XCTAssertFalse(reveal.revealNext())
    }

    func testHideAllRestartsTheReveal() {
        var reveal = reveal([1, 2])
        _ = reveal.revealNext()
        reveal.hideAll()
        XCTAssertEqual(reveal.visiblePlaces, [])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [2])
    }

    func testSamePlacesKeepProgressWhenStandingsRefresh() {
        var reveal = reveal([1, 2, 3])
        _ = reveal.revealNext()
        reveal.update(group: .level(hawksLevel), steps: steps([3, 2, 1]))
        XCTAssertEqual(reveal.visiblePlaces, [3])
    }

    func testChangedPlacesHideEverythingAgain() {
        var reveal = reveal([1, 2, 3])
        _ = reveal.revealNext()
        _ = reveal.revealNext()
        reveal.update(group: .level(hawksLevel), steps: steps([1, 2]))
        XCTAssertEqual(reveal.visiblePlaces, [])
        XCTAssertEqual(reveal.remaining, 2)
    }

    func testReplacingACarAtTheSamePlaceHidesEverythingAgain() {
        var reveal = reveal([1, 2], cars: [2: [20]])
        reveal.revealNext()
        reveal.update(group: .level(hawksLevel), steps: steps([1, 2], cars: [2: [21]]))
        XCTAssertEqual(reveal.visiblePlaces, [])
    }

    func testAddingATiedCarHidesEverythingAgain() {
        var reveal = reveal([1, 2], cars: [2: [20]])
        reveal.revealNext()
        reveal.update(group: .level(hawksLevel), steps: steps([1, 2], cars: [2: [20, 21]]))
        XCTAssertEqual(reveal.visiblePlaces, [])
    }

    func testSwitchingGroupHidesEverythingAgain() {
        var reveal = reveal([1, 2])
        reveal.revealNext()
        reveal.update(group: .open, steps: steps([1, 2]))
        XCTAssertEqual(reveal.visiblePlaces, [])
        XCTAssertEqual(reveal.remaining, 2)
    }

    func testSameGroupAndCarsInAnotherOrderKeepProgress() {
        var reveal = reveal([1, 2], cars: [2: [20, 21]])
        reveal.revealNext()
        reveal.update(group: .level(hawksLevel), steps: steps([2, 1], cars: [2: [21, 20]]))
        XCTAssertEqual(reveal.visiblePlaces, [2])
    }
}

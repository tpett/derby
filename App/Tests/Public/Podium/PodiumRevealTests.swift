import XCTest

@testable import DerbyApp

final class PodiumRevealTests: XCTestCase {
    func testRevealsLastPlaceFirst() {
        var reveal = PodiumReveal(places: [1, 2, 3])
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
        var reveal = PodiumReveal(places: [1])
        XCTAssertTrue(reveal.revealNext())
        XCTAssertFalse(reveal.revealNext())
        XCTAssertEqual(reveal.visiblePlaces, [1])
    }

    func testRevealOrderIgnoresInputOrderAndDuplicates() {
        var reveal = PodiumReveal(places: [2, 1, 2])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [2])
        XCTAssertEqual(reveal.remaining, 1)
    }

    func testSkippedPlaceNumbersRevealInDescendingOrder() {
        var reveal = PodiumReveal(places: [1, 2, 4])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [4])
    }

    func testEmptyPodiumIsCompleteAndRevealsNothing() {
        var reveal = PodiumReveal(places: [])
        XCTAssertTrue(reveal.isComplete)
        XCTAssertFalse(reveal.revealNext())
    }

    func testHideAllRestartsTheReveal() {
        var reveal = PodiumReveal(places: [1, 2])
        _ = reveal.revealNext()
        reveal.hideAll()
        XCTAssertEqual(reveal.visiblePlaces, [])
        _ = reveal.revealNext()
        XCTAssertEqual(reveal.visiblePlaces, [2])
    }

    func testSamePlacesKeepProgressWhenStandingsRefresh() {
        var reveal = PodiumReveal(places: [1, 2, 3])
        _ = reveal.revealNext()
        reveal.update(places: [3, 2, 1])
        XCTAssertEqual(reveal.visiblePlaces, [3])
    }

    func testChangedPlacesHideEverythingAgain() {
        var reveal = PodiumReveal(places: [1, 2, 3])
        _ = reveal.revealNext()
        _ = reveal.revealNext()
        reveal.update(places: [1, 2])
        XCTAssertEqual(reveal.visiblePlaces, [])
        XCTAssertEqual(reveal.remaining, 2)
    }
}

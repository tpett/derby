import XCTest

@testable import DerbyApp

final class LaneRowOrderTests: XCTestCase {
    func testLanesRunInOrderUnlessReversed() {
        for count in 2...4 {
            XCTAssertEqual(LaneRowOrder.lanes(laneCount: count, reversed: false), Array(1...count))
            XCTAssertEqual(
                LaneRowOrder.lanes(laneCount: count, reversed: true), Array((1...count).reversed()))
        }
    }

    func testReversingTwiceRestoresTheOrder() {
        let once = LaneRowOrder.lanes(laneCount: 4, reversed: true)
        XCTAssertEqual(once.reversed(), LaneRowOrder.lanes(laneCount: 4, reversed: false))
    }

    func testNoLanesAndOneLaneAreTheirOwnReverse() {
        XCTAssertEqual(LaneRowOrder.lanes(laneCount: 0, reversed: true), [])
        XCTAssertEqual(LaneRowOrder.lanes(laneCount: -1, reversed: false), [])
        XCTAssertEqual(LaneRowOrder.lanes(laneCount: 1, reversed: true), [1])
    }

    func testThePreviewNamesTheOrderNowRacingUses() {
        XCTAssertEqual(LaneRowOrder.preview(laneCount: 3, reversed: false), "Now Racing lists lanes 1, 2, 3.")
        XCTAssertEqual(LaneRowOrder.preview(laneCount: 3, reversed: true), "Now Racing lists lanes 3, 2, 1.")
    }
}

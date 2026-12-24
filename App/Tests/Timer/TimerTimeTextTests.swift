import XCTest

@testable import DerbyApp

final class TimerTimeTextTests: XCTestCase {
    func testTimesShowThreeDecimalsRoundedToTheNearestMillisecond() {
        let cases: [(Int, String)] = [
            (0, "0.000"), (3_000_000, "3.000"), (3_000_499, "3.000"), (3_000_500, "3.001"),
            (3_123_456, "3.123"), (59_999_600, "60.000"), (12_000_000, "12.000"),
            (999, "0.001"), (499, "0.000"),
        ]
        for (microseconds, text) in cases {
            XCTAssertEqual(TimerTimeText.seconds(microseconds: microseconds), text, "\(microseconds)")
        }
    }

    func testTheLargestTimeDoesNotOverflow() {
        XCTAssertFalse(TimerTimeText.seconds(microseconds: Int.max).isEmpty)
    }

    func testNegativeTimesShowADash() {
        XCTAssertEqual(TimerTimeText.seconds(microseconds: -1), "—")
        XCTAssertEqual(TimerTimeText.seconds(microseconds: Int.min), "—")
    }
}

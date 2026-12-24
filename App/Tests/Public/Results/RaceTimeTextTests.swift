import XCTest

@testable import DerbyApp

final class RaceTimeTextTests: XCTestCase {
    func testTimesShowFourDecimals() {
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 3_041_200), "3.0412")
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 5_000), "0.0050")
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 0), "0.0000")
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 12_000_000), "12.0000")
    }

    func testRoundsHalfUpAtTheFifthDecimal() {
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 3_041_249), "3.0412")
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 3_041_250), "3.0413")
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: 3_041_299), "3.0413")
    }

    func testLargestTimeDoesNotOverflow() {
        XCTAssertEqual(RaceTimeText.fourDecimals(microseconds: Int.max).prefix(4), "9223")
    }

    func testHundredMicrosRoundHalfUp() {
        XCTAssertEqual(RaceTimeText.hundredMicros(microseconds: 49), 0)
        XCTAssertEqual(RaceTimeText.hundredMicros(microseconds: 50), 1)
        XCTAssertEqual(RaceTimeText.hundredMicros(microseconds: 3_041_250), 30_413)
    }

    func testGapHasASignAndFourDecimals() {
        XCTAssertEqual(RaceTimeText.gap(hundredMicros: 132), "+0.0132")
        XCTAssertEqual(RaceTimeText.gap(hundredMicros: 0), "+0.0000")
        XCTAssertEqual(RaceTimeText.gap(hundredMicros: 10_000), "+1.0000")
    }
}

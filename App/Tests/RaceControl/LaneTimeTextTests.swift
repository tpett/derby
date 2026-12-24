import XCTest

@testable import DerbyApp

final class RaceTimeTextTests: XCTestCase {
    func testWholeSecondsKeepThreeDecimals() {
        XCTAssertEqual(RaceTimeText.text(microseconds: 3_000_000), "3.000")
        XCTAssertEqual(RaceTimeText.text(microseconds: 3_100_000), "3.100")
    }

    func testFinerTimesKeepEveryNonZeroDigitWithoutRounding() {
        XCTAssertEqual(RaceTimeText.text(microseconds: 3_041_200), "3.0412")
        XCTAssertEqual(RaceTimeText.text(microseconds: 3_041_209), "3.041209")
        XCTAssertEqual(RaceTimeText.text(microseconds: 1), "0.000001")
    }

    func testLargestTimeTheParserAcceptsStaysExact() {
        XCTAssertEqual(RaceTimeText.text(microseconds: 999_999_999), "999.999999")
    }

    func testEveryTextReparsesToTheSameMicroseconds() {
        for value in [1, 999, 1_000, 3_041_200, 3_100_000, 12_345_678, 999_999_999] {
            XCTAssertEqual(
                RaceTime(parsing: RaceTimeText.text(microseconds: value))?.microseconds, value)
        }
    }
}

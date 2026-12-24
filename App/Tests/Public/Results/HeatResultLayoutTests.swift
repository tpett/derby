import XCTest

@testable import DerbyApp

final class HeatResultLayoutTests: XCTestCase {
    func testFourRowsFitBelowTheTitleStrip() {
        XCTAssertLessThanOrEqual(HeatResultLayout.titleHeight + HeatResultLayout.contentHeight(rows: 4), 1080)
        for rows in 0...4 {
            XCTAssertLessThanOrEqual(
                HeatResultLayout.titleHeight + HeatResultLayout.contentHeight(rows: rows), 1080, "\(rows) rows")
        }
    }

    func testNameBoxIsWiderWithoutAPhoto() {
        let withPhoto = HeatResultLayout.nameBoxWidth(showsPhoto: true, timeColumnWidth: 380)
        let without = HeatResultLayout.nameBoxWidth(showsPhoto: false, timeColumnWidth: 380)
        XCTAssertGreaterThan(without, withPhoto)
        XCTAssertGreaterThan(withPhoto, 0)
    }

    func testNameBoxShrinksAsTheTimeColumnGrows() {
        XCTAssertGreaterThan(
            HeatResultLayout.nameBoxWidth(showsPhoto: true, timeColumnWidth: 300),
            HeatResultLayout.nameBoxWidth(showsPhoto: true, timeColumnWidth: 400))
    }

    func testNameBoxNeverGoesNegative() {
        XCTAssertEqual(HeatResultLayout.nameBoxWidth(showsPhoto: true, timeColumnWidth: 5_000), 0)
    }

    func testALongNameShrinksButStaysAtOrAbove56Pixels() {
        let box = HeatResultLayout.nameBoxWidth(showsPhoto: true, timeColumnWidth: 380)
        let fit = HeatResultLayout.nameFit(naturalWidth: box * 3, boxWidth: box)
        XCTAssertGreaterThanOrEqual(fit.size, 56)
        XCTAssertLessThan(fit.size, NameSize.heatResult)
        XCTAssertTrue(fit.truncates)
    }

    func testAShortNameKeepsTheFullSize() {
        let fit = HeatResultLayout.nameFit(naturalWidth: 200, boxWidth: 500)
        XCTAssertEqual(fit, TextFit(size: NameSize.heatResult, truncates: false))
    }

    func testLabelsAreNeverBelow24Pixels() {
        XCTAssertGreaterThanOrEqual(HeatResultLayout.captionSize, 24)
        XCTAssertGreaterThanOrEqual(HeatResultLayout.winnerLabelSize, 24)
        XCTAssertGreaterThanOrEqual(HeatResultLayout.gapSize, 24)
    }
}

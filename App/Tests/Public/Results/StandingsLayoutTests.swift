import XCTest

@testable import DerbyApp

final class StandingsLayoutTests: XCTestCase {
    func testTenRowsFitBelowTheTitleStrip() {
        XCTAssertLessThanOrEqual(StandingsLayout.titleHeight + StandingsLayout.contentHeight(rows: 10), 1080)
    }

    func testFewerRowsAreShorter() {
        XCTAssertLessThan(StandingsLayout.contentHeight(rows: 3), StandingsLayout.contentHeight(rows: 10))
    }

    func testRowHeightHoldsA56PixelName() {
        XCTAssertGreaterThanOrEqual(StandingsLayout.rowHeight, NameSize.standings)
        XCTAssertEqual(NameSize.standings, 56)
    }

    func testLevelLabelNarrowsTheNameBox() {
        let plain = StandingsLayout.nameBoxWidth(levelLabelWidth: nil)
        let labelled = StandingsLayout.nameBoxWidth(levelLabelWidth: 180)
        XCTAssertGreaterThan(plain, labelled)
        XCTAssertGreaterThan(labelled, 0)
    }

    func testNameBoxNeverGoesNegative() {
        XCTAssertEqual(StandingsLayout.nameBoxWidth(levelLabelWidth: 10_000), 0)
    }

    func testALongNameShrinksButStaysAtOrAbove56Pixels() {
        let box = StandingsLayout.nameBoxWidth(levelLabelWidth: 180)
        let fit = StandingsLayout.nameFit(naturalWidth: box * 4, boxWidth: box)
        XCTAssertEqual(fit.size, 56)
        XCTAssertTrue(fit.truncates)
    }

    func testLabelsAreNeverBelow24Pixels() {
        XCTAssertGreaterThanOrEqual(StandingsLayout.headerLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.levelLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.panelLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.panelDetailSize, 24)
    }
}

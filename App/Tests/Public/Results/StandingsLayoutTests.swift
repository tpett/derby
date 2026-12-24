import XCTest

@testable import DerbyApp

final class StandingsLayoutTests: XCTestCase {
    func testRowHeightHoldsTheNameAtTheLegibilityFloor() {
        XCTAssertGreaterThanOrEqual(NameSize.standings, PublicFit.minimumNameSize)
        XCTAssertGreaterThanOrEqual(StandingsLayout.rowHeight, NameSize.standings)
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

    func testLabelsAreNeverBelow24Pixels() {
        XCTAssertGreaterThanOrEqual(StandingsLayout.headerLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.levelLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.panelLabelSize, 24)
        XCTAssertGreaterThanOrEqual(StandingsLayout.panelDetailSize, 24)
    }

    func testFooterHoldsAPageLabelOfAtLeast24Pixels() {
        XCTAssertGreaterThanOrEqual(StandingsLayout.footerHeight, StandingsLayout.headerLabelSize)
    }

    func testTheFastestRunNameBoxFitsInsideItsPanel() {
        XCTAssertLessThanOrEqual(StandingsLayout.fastestNameBoxWidth, StandingsLayout.panelWidth)
    }
}

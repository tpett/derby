import XCTest

@testable import DerbyApp

final class UpNextLayoutTests: XCTestCase {
    func testPhotoFillsTheTopOfTheCardAtTheOwnersSize() {
        XCTAssertEqual(UpNextLayout.cardWidth, 560)
        XCTAssertEqual(UpNextLayout.photoWidth, 560)
        XCTAssertEqual(UpNextLayout.photoHeight, 231)
    }

    func testCardsGridFillsTheLeftColumnWithTwoColumns() {
        XCTAssertEqual(UpNextLayout.columns, 2)
        XCTAssertEqual(2 * UpNextLayout.cardWidth + UpNextLayout.gridSpacing, UpNextLayout.leftWidth)
        XCTAssertEqual(UpNextLayout.leftWidth + UpNextLayout.columnGap + UpNextLayout.rightWidth, 1920 - 2 * 64)
    }

    func testTwoRowsOfCardsFitBelowTheHeading() {
        let total =
            UpNextLayout.headingHeight + UpNextLayout.headingGap + 2 * UpNextLayout.cardHeight
            + UpNextLayout.gridSpacing
        XCTAssertLessThanOrEqual(total, 1080 - 128 - 2 * 40)
    }

    func testRightColumnFitsFiveRows() {
        let total = UpNextLayout.comingHeadingHeight + 5 * (UpNextLayout.comingRowHeight + UpNextLayout.comingSpacing)
        XCTAssertLessThanOrEqual(total, 1080 - 128 - 2 * 40)
    }

    func testRowsByCardCount() {
        XCTAssertEqual((1...4).map(UpNextLayout.rows(forCards:)), [1, 1, 2, 2])
        XCTAssertEqual(UpNextLayout.rows(forCards: 0), 0)
    }

    func testNameBoxLeavesRoomAfterTheNumber() {
        XCTAssertEqual(
            UpNextLayout.nameBoxWidth(numberWidth: 100),
            560 - 2 * 24 - 96 - 2 * 20 - 100)
        XCTAssertGreaterThan(UpNextLayout.nameBoxWidth(numberWidth: 0), UpNextLayout.nameBoxWidth(numberWidth: 100))
    }

    func testLabelsAreAtLeastTwentyFourPoints() {
        XCTAssertGreaterThanOrEqual(UpNextLayout.carNameSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(UpNextLayout.headingSubtitleSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(UpNextLayout.comingHeadingSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(UpNextLayout.comingTitleSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(UpNextLayout.comingNumberSize, PublicFit.minimumLabelSize)
    }

    func testRacerNameUsesTheUpNextSize() {
        XCTAssertEqual(UpNextLayout.nameSize, NameSize.upNext)
    }

    func testLaneColorsNeverChange() {
        XCTAssertEqual((1...4).map(SceneLane.color(forLane:)), [.orange, .sky, .tan, .green])
    }
}

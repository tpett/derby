import XCTest

@testable import DerbyApp

final class NowRacingLayoutTests: XCTestCase {
    func testRowsFitBetweenHeaderAndBottomStrip() {
        let rows = 4 * NowRacingLayout.rowHeight + 3 * NowRacingLayout.rowSpacing
        XCTAssertLessThanOrEqual(rows, NowRacingLayout.bodyHeight)
        XCTAssertEqual(
            NowRacingLayout.headerHeight + NowRacingLayout.stripHeight + 68 + NowRacingLayout.bodyHeight, 1080)
    }

    func testNameBoxGrowsWhenThePhotoTileIsRemoved() {
        let withPhoto = NowRacingLayout.nameBoxWidth(hasPhoto: true, hasChip: true)
        let without = NowRacingLayout.nameBoxWidth(hasPhoto: false, hasChip: true)
        XCTAssertEqual(
            without - withPhoto, PhotoSize(fittingWidth: NowRacingLayout.photoWidth).width + NowRacingLayout.gap)
    }

    func testNameBoxGrowsWhenThereIsNoChip() {
        XCTAssertGreaterThan(
            NowRacingLayout.nameBoxWidth(hasPhoto: true, hasChip: false),
            NowRacingLayout.nameBoxWidth(hasPhoto: true, hasChip: true))
    }

    func testPhotoIsFourByThree() {
        let photo = PhotoSize(fittingWidth: NowRacingLayout.photoWidth)
        XCTAssertEqual(photo.width * 3, photo.height * 4)
        XCTAssertLessThanOrEqual(photo.height, NowRacingLayout.rowHeight)
    }

    func testLabelsAreAtLeastTwentyFourPoints() {
        XCTAssertGreaterThanOrEqual(NowRacingLayout.carLabelSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(NowRacingLayout.chipSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(NowRacingLayout.detailSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(NowRacingLayout.stripSize, PublicFit.minimumLabelSize)
    }

    func testRacerNameUsesTheNowRacingSizeAndNeverShrinksBelowTheFloor() {
        let fit = PublicFit.name(
            baseSize: NameSize.nowRacing, naturalWidth: 10_000,
            boxWidth: NowRacingLayout.nameBoxWidth(hasPhoto: true, hasChip: true))
        XCTAssertGreaterThanOrEqual(fit.size, PublicFit.minimumNameSize)
        XCTAssertTrue(fit.truncates)
    }
}

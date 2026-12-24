import XCTest

@testable import DerbyApp

final class NowRacingLayoutTests: XCTestCase {
    func testNameBoxGrowsWhenThePhotoTileIsRemoved() {
        XCTAssertGreaterThan(
            NowRacingLayout.nameBoxWidth(hasPhoto: false, hasChip: true),
            NowRacingLayout.nameBoxWidth(hasPhoto: true, hasChip: true))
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
}

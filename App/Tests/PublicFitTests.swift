import XCTest

@testable import DerbyApp

final class PublicFitTests: XCTestCase {
    func testNameThatFitsKeepsBaseSize() {
        let fit = PublicFit.name(baseSize: 96, naturalWidth: 500, boxWidth: 600)
        XCTAssertEqual(fit, TextFit(size: 96, truncates: false))
    }

    func testNameExactlyFillingBoxIsNotShrunk() {
        let fit = PublicFit.name(baseSize: 96, naturalWidth: 600, boxWidth: 600)
        XCTAssertEqual(fit, TextFit(size: 96, truncates: false))
    }

    func testNameShrinksByMeasuredWidthRatio() {
        let fit = PublicFit.name(baseSize: 100, naturalWidth: 1000, boxWidth: 800)
        XCTAssertEqual(fit, TextFit(size: 80, truncates: false))
    }

    func testNameShrinkRoundsDownSoItNeverOverflows() {
        let fit = PublicFit.name(baseSize: 100, naturalWidth: 1000, boxWidth: 799)
        XCTAssertEqual(fit, TextFit(size: 79, truncates: false))
    }

    func testNameNeverShrinksBelowSeventyPercent() {
        let fit = PublicFit.name(baseSize: 100, naturalWidth: 1000, boxWidth: 500)
        XCTAssertEqual(fit, TextFit(size: 70, truncates: true))
    }

    func testNameSeventyPercentFloorRoundsUp() {
        let fit = PublicFit.name(baseSize: 99, naturalWidth: 1000, boxWidth: 100)
        XCTAssertEqual(fit.size, 70)
    }

    func testNameNeverShrinksBelow56PixelsEvenWhenSeventyPercentIsSmaller() {
        let fit = PublicFit.name(baseSize: 64, naturalWidth: 1000, boxWidth: 100)
        XCTAssertEqual(fit, TextFit(size: 56, truncates: true))
    }

    func testNameShrinkingToExactlyTheFloorDoesNotTruncate() {
        let fit = PublicFit.name(baseSize: 80, naturalWidth: 1000, boxWidth: 700)
        XCTAssertEqual(fit, TextFit(size: 56, truncates: false))
    }

    func testNameAtMinimumBaseNeverShrinksAndTruncatesWhenOverflowing() {
        XCTAssertEqual(
            PublicFit.name(baseSize: 56, naturalWidth: 140, boxWidth: 120),
            TextFit(size: 56, truncates: true))
        XCTAssertEqual(
            PublicFit.name(baseSize: 56, naturalWidth: 120, boxWidth: 120),
            TextFit(size: 56, truncates: false))
    }

    func testNameTruncationUsesTheMeasuredWidthAtTheSuppliedBase() {
        XCTAssertEqual(
            PublicFit.name(baseSize: 64, naturalWidth: 150, boxWidth: 120),
            TextFit(size: 56, truncates: true))
        XCTAssertEqual(
            PublicFit.name(baseSize: 64, naturalWidth: 130, boxWidth: 120),
            TextFit(size: 59, truncates: false))
    }

    func testDocumentedNameSizesRespectTheLegibilityRules() {
        for size in [NameSize.nowRacing, NameSize.heatResult] {
            XCTAssertGreaterThanOrEqual(size, 64)
        }
        for size in NameSize.all {
            XCTAssertGreaterThanOrEqual(size, PublicFit.minimumNameSize)
        }
        XCTAssertEqual(NameSize.nowRacing, 84)
        XCTAssertEqual(NameSize.heatResult, 84)
    }

    func testNameWithHugeBaseSizeDoesNotOverflow() {
        XCTAssertEqual(
            PublicFit.name(baseSize: Int.max, naturalWidth: 10, boxWidth: 8),
            TextFit(size: 7_378_697_629_483_820_645, truncates: false))
    }

    func testHeaderTitleWithHugeBaseSizeDoesNotOverflow() {
        let fit = PublicFit.headerTitle(baseSize: Int.max, naturalWidth: 10, boxWidth: 6)
        XCTAssertEqual(fit, TextFit(size: 5_534_023_222_112_865_484, truncates: false))
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: Int.max, naturalWidth: 10, boxWidth: 0),
            TextFit(size: 4_611_686_018_427_387_904, truncates: true))
    }

    func testNegativeBoxWidthTruncatesAtFloor() {
        XCTAssertEqual(
            PublicFit.name(baseSize: 100, naturalWidth: 300, boxWidth: -50),
            TextFit(size: 70, truncates: true))
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 300, boxWidth: -50),
            TextFit(size: 20, truncates: true))
    }

    func testHeaderTitleExactlyFittingKeepsBaseSize() {
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 500, boxWidth: 500),
            TextFit(size: 40, truncates: false))
    }

    func testHeaderTitleShrinkingToExactlyHalfDoesNotTruncate() {
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 1000, boxWidth: 500),
            TextFit(size: 20, truncates: false))
    }

    func testNameWithZeroWidthTextKeepsBaseSize() {
        XCTAssertEqual(
            PublicFit.name(baseSize: 64, naturalWidth: 0, boxWidth: 300),
            TextFit(size: 64, truncates: false))
    }

    func testNameWithEmptyBoxTruncatesAtFloor() {
        XCTAssertEqual(
            PublicFit.name(baseSize: 64, naturalWidth: 300, boxWidth: 0),
            TextFit(size: 56, truncates: true))
    }

    func testNameFitSurvivesHugeMeasurements() {
        let fit = PublicFit.name(baseSize: 96, naturalWidth: Int.max, boxWidth: Int.max - 1)
        XCTAssertGreaterThanOrEqual(fit.size, 67)
        XCTAssertLessThanOrEqual(fit.size, 96)
    }

    func testLabelNeverBelow24() {
        XCTAssertEqual(PublicFit.label(requestedSize: 20), 24)
        XCTAssertEqual(PublicFit.label(requestedSize: 23), 24)
        XCTAssertEqual(PublicFit.label(requestedSize: 24), 24)
        XCTAssertEqual(PublicFit.label(requestedSize: 32), 32)
    }

    func testHeaderTitleThatFitsKeepsBaseSize() {
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 400, boxWidth: 500),
            TextFit(size: 40, truncates: false))
    }

    func testHeaderTitleShrinksByMeasuredRatio() {
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 1000, boxWidth: 600),
            TextFit(size: 24, truncates: false))
    }

    func testHeaderTitleStopsAtHalfThenTruncates() {
        XCTAssertEqual(
            PublicFit.headerTitle(baseSize: 40, naturalWidth: 1000, boxWidth: 300),
            TextFit(size: 20, truncates: true))
    }

    func testHeaderTitleHalfRoundsUp() {
        XCTAssertEqual(PublicFit.headerTitle(baseSize: 41, naturalWidth: 1000, boxWidth: 1).size, 21)
    }

    func testTroopLineGetsRaceDaySuffix() {
        XCTAssertEqual(PublicFit.headerTroopLine("Troop TX-2456"), "Troop TX-2456 · Race Day")
    }

    func testTroopLineIsHiddenWhenEmptyOrBlank() {
        XCTAssertNil(PublicFit.headerTroopLine(""))
        XCTAssertNil(PublicFit.headerTroopLine("  \n "))
    }

    func testTroopLineIsTrimmedBeforeSuffix() {
        XCTAssertEqual(PublicFit.headerTroopLine("  Troop 9 "), "Troop 9 · Race Day")
    }

    func testWelcomeTroopLineGetsPresentsSuffix() {
        XCTAssertEqual(PublicFit.welcomeTroopLine("Troop TX-2456"), "Troop TX-2456 presents")
        XCTAssertNil(PublicFit.welcomeTroopLine(" "))
    }

    func testPhotoTileOnlyWhenPhotosOnAndCarHasPhoto() {
        XCTAssertTrue(PublicFit.showsPhotoTile(photosEnabled: true, hasPhoto: true))
        XCTAssertFalse(PublicFit.showsPhotoTile(photosEnabled: true, hasPhoto: false))
        XCTAssertFalse(PublicFit.showsPhotoTile(photosEnabled: false, hasPhoto: true))
        XCTAssertFalse(PublicFit.showsPhotoTile(photosEnabled: false, hasPhoto: false))
    }
}

final class LogoBoxTests: XCTestCase {
    func testBoxHeights() {
        XCTAssertEqual(LogoPlacement.header.boxHeight, 72)
        XCTAssertEqual(LogoPlacement.welcome.boxHeight, 88)
        XCTAssertEqual(LogoPlacement.sidebar.boxHeight, 44)
    }

    func testMaxWidthIsThreeTimesHeightInHeaderAndWelcomeOnly() {
        XCTAssertEqual(LogoPlacement.header.boxWidth, 216)
        XCTAssertEqual(LogoPlacement.welcome.boxWidth, 264)
        XCTAssertEqual(LogoPlacement.sidebar.boxWidth, 44)
    }

    func testSquareLogoFillsBoxHeight() {
        XCTAssertEqual(LogoPlacement.header.fit(imageWidth: 500, imageHeight: 500), LogoSize(width: 72, height: 72))
    }

    func testWideLogoIsLimitedByWidthKeepingAspect() {
        XCTAssertEqual(LogoPlacement.header.fit(imageWidth: 1000, imageHeight: 250), LogoSize(width: 216, height: 54))
    }

    func testModeratelyWideLogoIsLimitedByHeight() {
        XCTAssertEqual(LogoPlacement.welcome.fit(imageWidth: 400, imageHeight: 200), LogoSize(width: 176, height: 88))
    }

    func testSidebarLogoStaysInsideSquare() {
        XCTAssertEqual(LogoPlacement.sidebar.fit(imageWidth: 400, imageHeight: 200), LogoSize(width: 44, height: 22))
        XCTAssertEqual(LogoPlacement.sidebar.fit(imageWidth: 200, imageHeight: 400), LogoSize(width: 22, height: 44))
    }

    func testFitNeverExceedsBoxForAnyAspect() {
        for placement in [LogoPlacement.header, .welcome, .sidebar] {
            for (w, h) in [(1, 1000), (1000, 1), (3, 7), (999, 13), (Int.max, 1), (1, Int.max)] {
                let size = placement.fit(imageWidth: w, imageHeight: h)
                XCTAssertNotNil(size, "\(placement) \(w)x\(h)")
                XCTAssertLessThanOrEqual(size?.width ?? .max, placement.boxWidth)
                XCTAssertLessThanOrEqual(size?.height ?? .max, placement.boxHeight)
                XCTAssertGreaterThanOrEqual(size?.width ?? 0, 1)
                XCTAssertGreaterThanOrEqual(size?.height ?? 0, 1)
            }
        }
    }

    func testDegenerateImageHasNoLogoBox() {
        XCTAssertNil(LogoPlacement.header.fit(imageWidth: 0, imageHeight: 100))
        XCTAssertNil(LogoPlacement.header.fit(imageWidth: 100, imageHeight: 0))
        XCTAssertNil(LogoPlacement.header.fit(imageWidth: -5, imageHeight: 100))
    }
}

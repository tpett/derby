import XCTest

@testable import DerbyApp

final class SceneHeaderLayoutTests: XCTestCase {
    func testTitleBoxShrinksWithTheTrailingSceneName() {
        XCTAssertEqual(
            SceneHeaderLayout.titleBoxWidth(logo: nil, trailingWidth: 400),
            1920 - 2 * 64 - 400 - SceneHeaderLayout.minimumGap)
    }

    func testLogoTakesItsWidthAndGap() {
        let without = SceneHeaderLayout.titleBoxWidth(logo: nil, trailingWidth: 400)
        let with = SceneHeaderLayout.titleBoxWidth(logo: LogoSize(width: 72, height: 72), trailingWidth: 400)
        XCTAssertEqual(without - with, 72 + SceneHeaderLayout.logoGap)
    }

    func testTitleBoxNeverNegative() {
        XCTAssertEqual(SceneHeaderLayout.titleBoxWidth(logo: nil, trailingWidth: 5000), 0)
    }

    func testTroopLineIsAtLeastTwentyFourPoints() {
        XCTAssertGreaterThanOrEqual(SceneHeaderLayout.troopSize, PublicFit.minimumLabelSize)
    }

    func testTroopLineHasRaceDaySuffixOrHides() {
        XCTAssertEqual(SceneHeaderLayout.troopText("Troop TX-2456"), "Troop TX-2456 · Race Day")
        XCTAssertNil(SceneHeaderLayout.troopText(nil))
        XCTAssertNil(SceneHeaderLayout.troopText(" "))
    }

    func testLogoUsesThePublicHeaderBox() {
        XCTAssertEqual(
            SceneHeaderLayout.logoSize(pixelWidth: 1000, pixelHeight: 1000), LogoSize(width: 72, height: 72))
        XCTAssertEqual(
            SceneHeaderLayout.logoSize(pixelWidth: 4000, pixelHeight: 1000), LogoSize(width: 216, height: 54))
        XCTAssertNil(SceneHeaderLayout.logoSize(pixelWidth: 0, pixelHeight: 10))
    }
}

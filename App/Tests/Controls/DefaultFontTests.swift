import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class DefaultFontTests: XCTestCase {
    private let sample = "Mmmm WWWW iiii llll 1111 0000 gggg"

    func testTextWithoutAFontRendersInOpenSans() {
        let bare = LayoutProbe.fittingWidth(of: Text(sample))
        let inherited = LayoutProbe.fittingWidth(of: Text(sample).appDefaultFont(size: 30))
        let explicit = LayoutProbe.fittingWidth(of: Text(sample).font(Theme.font(size: 30)))
        XCTAssertEqual(inherited, explicit, accuracy: 0.5)
        XCTAssertGreaterThan(abs(inherited - bare), 20)
    }

    func testAnExplicitFontStillWinsOverTheDefault() {
        let styled = LayoutProbe.fittingWidth(of: Text(sample).font(Theme.font(size: 20)).appDefaultFont(size: 30))
        let explicit = LayoutProbe.fittingWidth(of: Text(sample).font(Theme.font(size: 20)))
        XCTAssertEqual(styled, explicit, accuracy: 0.5)
    }
}

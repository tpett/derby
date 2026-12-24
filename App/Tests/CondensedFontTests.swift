import AppKit
import CoreText
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class CondensedFontTests: XCTestCase {
    private func variation(_ font: CTFont, axis: UInt32) -> Double? {
        let values = CTFontCopyVariation(font) as? [NSNumber: NSNumber]
        return values?[NSNumber(value: axis)]?.doubleValue
    }

    func testFontIsOpenSansAtWidth75AndRequestedWeight() {
        for weight in [700.0, 800.0] {
            let font = CondensedFont.ctFont(size: 64, weight: weight)
            XCTAssertEqual(CTFontGetSize(font), 64)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Open Sans")
            XCTAssertEqual(variation(font, axis: 0x7764_7468), 75)
            XCTAssertEqual(variation(font, axis: 0x7767_6874), weight)
        }
    }

    func testFontHasTabularFiguresOn() {
        let font = CondensedFont.ctFont(size: 64, weight: 800)
        let one = CondensedFont.width(of: "1111", size: 64, weight: 800)
        let eight = CondensedFont.width(of: "8888", size: 64, weight: 800)
        XCTAssertEqual(one, eight, accuracy: 0.01)
        XCTAssertNotNil(font)
    }

    func testFontsAreCachedPerSizeAndWeight() {
        let a = CondensedFont.ctFont(size: 64, weight: 800)
        XCTAssertTrue(a === CondensedFont.ctFont(size: 64, weight: 800))
        XCTAssertFalse(a === CondensedFont.ctFont(size: 65, weight: 800))
        XCTAssertFalse(a === CondensedFont.ctFont(size: 64, weight: 700))
    }

    func testCondensedIsNarrowerThanNormalWidthButNotByAFixedFactor() {
        let text = "Maximilian Featherstone"
        let condensed = CondensedFont.width(of: text, size: 64, weight: 800)
        let normal = CTLineGetTypographicBounds(
            CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: text,
                    attributes: [
                        kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName(
                            "Open Sans" as CFString, 64, nil)
                    ])), nil, nil, nil)
        XCTAssertLessThan(condensed, normal)
    }

    func testWidthScalesLinearlyWithSize() {
        let small = CondensedFont.width(of: "Racer Name", size: 32, weight: 800)
        let large = CondensedFont.width(of: "Racer Name", size: 64, weight: 800)
        XCTAssertEqual(large, small * 2, accuracy: 0.5)
    }

    func testMeasuredIntegerWidthRoundsUp() {
        let exact = CondensedFont.width(of: "Racer Name", size: 64, weight: 800)
        XCTAssertEqual(CondensedFont.measuredWidth(of: "Racer Name", size: 64, weight: 800), Int(exact.rounded(.up)))
    }

    func testSwiftUIFontFromCTFontRendersCondensed() {
        let text = "Maximilian Featherstone"
        let ct = CondensedFont.ctFont(size: 64, weight: 800)
        let measured = CondensedFont.width(of: text, size: 64, weight: 800)

        let host = NSHostingView(rootView: Text(text).font(CondensedFont.font(size: 64, weight: 800)).fixedSize())
        let rendered = host.fittingSize.width
        XCTAssertEqual(rendered, measured, accuracy: 2, "SwiftUI Font(ctFont) must lay out like the CTFont")

        let normal = NSHostingView(rootView: Text(text).font(.custom("Open Sans", fixedSize: 64)).fixedSize())
        XCTAssertLessThan(rendered, normal.fittingSize.width)
        XCTAssertNotNil(ct)
    }
}

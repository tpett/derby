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

    private func width(of text: String, font: CTFont) -> Double {
        let attributed = NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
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

    func testFontHasTnumFeatureEnabled() throws {
        let font = CondensedFont.ctFont(size: 64, weight: 800)
        let features = try XCTUnwrap(
            CTFontDescriptorCopyAttribute(CTFontCopyFontDescriptor(font), kCTFontFeatureSettingsAttribute)
                as? [[String: Any]])
        let tnum = features.first { $0[kCTFontOpenTypeFeatureTag as String] as? String == "tnum" }
        XCTAssertEqual(tnum?[kCTFontOpenTypeFeatureValue as String] as? Int, 1)
    }

    func testFontsAreCachedPerSizeAndWeight() {
        let a = CondensedFont.ctFont(size: 64, weight: 800)
        XCTAssertTrue(a === CondensedFont.ctFont(size: 64, weight: 800))
        XCTAssertFalse(a === CondensedFont.ctFont(size: 65, weight: 800))
        XCTAssertFalse(a === CondensedFont.ctFont(size: 64, weight: 700))
    }

    func testCondensedIsNarrowerThanSameWeightAtWidth100() {
        let text = "Maximilian Featherstone"
        let condensed = CondensedFont.width(of: text, size: 64, weight: 800)
        let normalFont = CondensedFont.variableFont(size: 64, weight: 800, width: 100)
        XCTAssertEqual(variation(normalFont, axis: 0x7767_6874), 800)
        XCTAssertLessThan(condensed, width(of: text, font: normalFont))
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
        let measured = CondensedFont.width(of: text, size: 64, weight: 800)

        let host = NSHostingView(rootView: Text(text).font(CondensedFont.font(size: 64, weight: 800)).fixedSize())
        let rendered = host.fittingSize.width
        XCTAssertEqual(rendered, measured, accuracy: 2, "SwiftUI Font(ctFont) must lay out like the CTFont")

        let wide = CondensedFont.variableFont(size: 64, weight: 800, width: 100)
        let normal = NSHostingView(rootView: Text(text).font(Font(wide)).fixedSize())
        XCTAssertLessThan(rendered, normal.fittingSize.width)
    }
}

import CoreText
import Foundation
import SwiftUI

enum CondensedFont {
    private static let widthAxis: NSNumber = 0x7764_7468
    private static let weightAxis: NSNumber = 0x7767_6874

    private struct Key: Hashable {
        var size: Double
        var weight: Double
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var fonts: [Key: CTFont] = [:]

        func font(for key: Key, make: () -> CTFont) -> CTFont {
            lock.lock()
            defer { lock.unlock() }
            if let cached = fonts[key] { return cached }
            let font = make()
            fonts[key] = font
            return font
        }
    }

    private final class BundleToken {}

    private static let cache = Cache()

    nonisolated(unsafe) private static let base: CTFontDescriptor = {
        guard
            let url = Bundle(for: BundleToken.self).url(
                forResource: "OpenSans[wdth,wght]", withExtension: "ttf", subdirectory: "Fonts"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
            let first = descriptors.first
        else { preconditionFailure("Bundled Open Sans variable font is missing") }
        return first
    }()

    static func ctFont(size: CGFloat, weight: Double) -> CTFont {
        cache.font(for: Key(size: Double(size), weight: weight)) {
            variableFont(size: size, weight: weight, width: 75)
        }
    }

    static func variableFont(size: CGFloat, weight: Double, width: Double) -> CTFont {
        let attributes: [CFString: Any] = [
            kCTFontVariationAttribute: [widthAxis: width, weightAxis: weight],
            kCTFontFeatureSettingsAttribute: [
                [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1]
            ],
        ]
        return CTFontCreateWithFontDescriptor(
            CTFontDescriptorCreateCopyWithAttributes(base, attributes as CFDictionary), size, nil)
    }

    static func font(size: CGFloat, weight: Double = 800) -> Font {
        Font(ctFont(size: size, weight: weight))
    }

    static func width(of text: String, size: CGFloat, weight: Double = 800) -> Double {
        let attributed = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ctFont(size: size, weight: weight)])
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
    }

    static func measuredWidth(of text: String, size: CGFloat, weight: Double = 800) -> Int {
        Int(width(of: text, size: size, weight: weight).rounded(.up))
    }
}

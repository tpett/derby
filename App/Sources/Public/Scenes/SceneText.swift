import AppKit
import CoreText
import SwiftUI

enum SceneText {
    static func labelWidth(_ text: String, size: Int, weight: Double = 600, tracking: Double = 0) -> Int {
        let font = CondensedFont.variableFont(size: CGFloat(size), weight: weight, width: 100)
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                .kern: tracking,
            ])
        return Int(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil).rounded(.up))
    }

    static func label(_ size: Int, weight: Font.Weight = .semibold) -> Font {
        .custom(Theme.fontFamily, size: CGFloat(size)).weight(weight)
    }
}

extension NSImage {
    var pixelSize: (width: Int, height: Int) {
        let best = representations.max { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }
        guard let best, best.pixelsWide > 0, best.pixelsHigh > 0 else {
            return (Int(size.width), Int(size.height))
        }
        return (best.pixelsWide, best.pixelsHigh)
    }
}

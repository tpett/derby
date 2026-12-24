import AppKit
import SwiftUI
import XCTest

@testable import DerbyApp

final class ThemeTests: XCTestCase {
    /// The Trail Life palette values docs/branding.md marks "Guide"; the derived tokens are free to change.
    private let guideColors: [ThemeToken: UInt32] = [
        .navy: 0x003B59, .orange: 0xF49322, .sky: 0x4FA7C5, .tan: 0xD8CCB7, .green: 0x728E38, .red: 0xBA262E,
    ]

    func testGuideColorsKeepTheirBrandHex() {
        for (token, hex) in guideColors {
            XCTAssertEqual(token.hex, hex, "\(token)")
        }
    }

    /// WCAG relative luminance contrast.
    private func contrast(_ text: ThemeToken, on background: ThemeToken) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let value = Double((hex >> shift) & 0xFF) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (a, b) = (luminance(text.hex), luminance(background.hex))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    func testPublicTextMeetsTheLargeTextContrastFloorOnItsDocumentedBackgrounds() {
        let pairs: [(ThemeToken, ThemeToken)] = [
            (.cream, .navy), (.cream, .navyDeep), (.tan, .navy), (.tan, .navyDeep),
            (.orange, .navyDeep), (.greenBright, .navy),
            (.navyDeep, .orange), (.navyDeep, .sky), (.navyDeep, .tan), (.navyDeep, .green),
        ]
        for (text, background) in pairs {
            XCTAssertGreaterThanOrEqual(contrast(text, on: background), 3, "\(text) on \(background)")
        }
    }

    func testManagementTextMeetsTheBodyTextContrastFloorOnItsBackgrounds() {
        let pairs: [(ThemeToken, ThemeToken)] = [
            (.ink, .paper), (.ink, .card), (.inkMuted, .paper), (.inkMuted, .card),
            (.link, .paper), (.link, .card), (.red, .paper), (.red, .card),
            (.chipGoodText, .chipGoodBackground), (.chipAttentionText, .chipAttentionBackground),
            (.chipFailedText, .chipFailedBackground), (.chipNeutralText, .chipNeutralBackground),
        ]
        for (text, background) in pairs {
            XCTAssertGreaterThanOrEqual(contrast(text, on: background), 4.5, "\(text) on \(background)")
        }
    }

    func testColorsRenderTheirHex() throws {
        for token in ThemeToken.allCases {
            let color = try XCTUnwrap(NSColor(Theme.color(token)).usingColorSpace(.sRGB), "\(token)")
            let rgb =
                (UInt32((color.redComponent * 255).rounded()) << 16)
                | (UInt32((color.greenComponent * 255).rounded()) << 8)
                | UInt32((color.blueComponent * 255).rounded())
            XCTAssertEqual(rgb, token.hex, "\(token)")
        }
    }
}

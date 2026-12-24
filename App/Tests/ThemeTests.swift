import AppKit
import SwiftUI
import XCTest

@testable import DerbyApp

/// Every value is copied from the Color section of docs/branding.md.
final class ThemeTests: XCTestCase {
    private let expected: [ThemeToken: UInt32] = [
        .navy: 0x003B59, .navyDeep: 0x00293E, .navyDarkest: 0x001B2B, .navyLine: 0x1B5E80,
        .photoA: 0x0B4666, .photoB: 0x0F4F72,
        .orange: 0xF49322, .sky: 0x4FA7C5, .tan: 0xD8CCB7, .green: 0x728E38, .greenBright: 0xA8C46A,
        .cream: 0xF3EBD8,
        .gold: 0xE9B949, .silver: 0xC9D0C6, .bronze: 0xD08F5E, .fourth: 0x8FA9B8,
        .paper: 0xF4EEDF, .card: 0xFBF8F0, .cardLine: 0xDDD3BC, .fieldLine: 0xC9BE9F,
        .ink: 0x0B2A3B, .inkMuted: 0x736866, .link: 0xA84A08, .red: 0xBA262E,
        .chipGoodBackground: 0xE3EBD0, .chipGoodText: 0x34441C,
        .chipAttentionBackground: 0xFBE6CF, .chipAttentionText: 0x7A3505,
        .chipFailedBackground: 0xF6D8D2, .chipFailedText: 0xBA262E,
        .chipNeutralBackground: 0xE9E1CB, .chipNeutralText: 0x2B4655,
        .connectedDot: 0x5B7A2C, .bannerBorder: 0xE8B27A, .tableLine: 0xE6DDC7,
        .photoPreviewStripe: 0xF0E9D6, .inputWhite: 0xFFFFFF,
    ]

    func testEveryTokenHasItsBrandingHex() {
        XCTAssertEqual(Set(expected.keys), Set(ThemeToken.allCases))
        for token in ThemeToken.allCases {
            XCTAssertEqual(token.hex, expected[token], "\(token)")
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

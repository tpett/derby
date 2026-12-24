import SwiftUI

enum ThemeToken: CaseIterable {
    case navy, navyDeep, navyDarkest, navyLine, photoA, photoB
    case orange, sky, tan, green, greenBright, cream
    case gold, silver, bronze, fourth
    case paper, card, cardLine, fieldLine, ink, inkMuted, link, red
    case chipGoodBackground, chipGoodText, chipAttentionBackground, chipAttentionText
    case chipFailedBackground, chipFailedText, chipNeutralBackground, chipNeutralText
    case connectedDot, bannerBorder, tableLine, photoPreviewStripe, inputWhite

    var hex: UInt32 {
        switch self {
        case .navy: 0x003B59
        case .navyDeep: 0x00293E
        case .navyDarkest: 0x001B2B
        case .navyLine: 0x1B5E80
        case .photoA: 0x0B4666
        case .photoB: 0x0F4F72
        case .orange: 0xF49322
        case .sky: 0x4FA7C5
        case .tan: 0xD8CCB7
        case .green: 0x728E38
        case .greenBright: 0xA8C46A
        case .cream: 0xF3EBD8
        case .gold: 0xE9B949
        case .silver: 0xC9D0C6
        case .bronze: 0xD08F5E
        case .fourth: 0x8FA9B8
        case .paper: 0xF4EEDF
        case .card: 0xFBF8F0
        case .cardLine: 0xDDD3BC
        case .fieldLine: 0xC9BE9F
        case .ink: 0x0B2A3B
        case .inkMuted: 0x736866
        case .link: 0xA84A08
        case .red: 0xBA262E
        case .chipGoodBackground: 0xE3EBD0
        case .chipGoodText: 0x34441C
        case .chipAttentionBackground: 0xFBE6CF
        case .chipAttentionText: 0x7A3505
        case .chipFailedBackground: 0xF6D8D2
        case .chipFailedText: 0xBA262E
        case .chipNeutralBackground: 0xE9E1CB
        case .chipNeutralText: 0x2B4655
        case .connectedDot: 0x5B7A2C
        case .bannerBorder: 0xE8B27A
        case .tableLine: 0xE6DDC7
        case .photoPreviewStripe: 0xF0E9D6
        case .inputWhite: 0xFFFFFF
        }
    }
}

enum Theme {
    static func color(_ token: ThemeToken) -> Color {
        let hex = token.hex
        return Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    static let fontFamily = "Open Sans"
    static let defaultTextSize: CGFloat = 13

    static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(fontFamily, size: size).weight(weight)
    }

    /// The one exception to Open Sans: the raw timer log, whose hex and ASCII dumps need fixed columns.
    static func monoFont(size: CGFloat) -> Font {
        .system(size: size, design: .monospaced)
    }
}

extension View {
    func appDefaultFont(size: CGFloat = Theme.defaultTextSize) -> some View {
        font(Theme.font(size: size))
    }
}

import SwiftUI

enum ThemeToken: CaseIterable {
    case navy, navyDeep, navyDarkest, navyLine, photoA, photoB
    case orange, sky, tan, green, greenBright, cream
    case gold, silver, bronze, fourth
    case paper, card, cardLine, fieldLine, ink, inkMuted, link, red
    case chipGoodBackground, chipGoodText, chipAttentionBackground, chipAttentionText
    case chipFailedBackground, chipFailedText, chipNeutralBackground, chipNeutralText
    case connectedDot, bannerBorder, tableLine, photoPreviewStripe, inputWhite

    var hex: UInt32 { 0 }
}

enum Theme {
    static func color(_ token: ThemeToken) -> Color { .black }
}

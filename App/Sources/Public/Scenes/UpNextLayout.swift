enum UpNextLayout {
    static let columns = 2
    static let cardWidth = 560
    static let cardHeight = 382
    static let photoWidth = cardWidth
    static let photoHeight = 231
    static let gridSpacing = 24
    static let leftWidth = columns * cardWidth + (columns - 1) * gridSpacing
    static let columnGap = 48
    static let rightWidth = 600
    static let headingHeight = 60
    static let headingGap = 24

    static let comingHeadingHeight = 60
    static let comingRowHeight = 140
    static let comingSpacing = 16

    static let cardPadding = 24
    static let cardGap = 20
    static let laneCircle = 96

    static let nameSize = NameSize.upNext
    static let carNameSize = 30
    static let carLineHeight = 41
    static let numberSize = 72
    static let laneNumberSize = 64
    static let headingTitleSize = 56
    static let headingSubtitleSize = PublicFit.label(requestedSize: 30)
    static let comingHeadingSize = PublicFit.label(requestedSize: 30)
    static let comingTitleSize = 48
    static let comingNumberSize = 40

    static func rows(forCards count: Int) -> Int {
        (count + columns - 1) / columns
    }

    static let photoFreeNameBoxWidth = cardWidth - 2 * cardPadding
    static let photoFreeNameLines = 2

    static func nameBoxWidth(numberWidth: Int) -> Int {
        cardWidth - 2 * cardPadding - laneCircle - 2 * cardGap - numberWidth
    }
}

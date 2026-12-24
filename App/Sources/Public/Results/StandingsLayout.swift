enum StandingsLayout {
    static let contentWidth = 1792
    static let titleHeight = 128
    static let titleBoxWidth = 1100
    static let titleSize = 88
    static let verticalPadding = 28
    static let columnGap = 48
    static let panelWidth = 500
    static let headerHeight = 48
    static let rowHeight = 74
    static let rowGap = 4
    static let rowPadding = 28
    static let rankWidth = 110
    static let carWidth = 120
    static let timeWidth = 230
    static let levelGap = 20
    static let rankSize = 56
    static let detailSize = 48
    static let headerLabelSize = 24
    static let levelLabelSize = 26
    static let panelLabelSize = 24
    static let panelDetailSize = 30
    static let panelValueSize = 96
    static let footerHeight = 32
    static let panelPadding = 28
    static let panelHorizontalPadding = 32
    static let panelSpacing = 8
    static let panelGap = 20
    static let panelNameLine = 56
    static let panelCaptionLine = 36
    static let panelNoteHeight = 120
    static let panelBarHeight = 16
    static let panelLabelLine = 32

    static func contentHeight(rows: Int, showsFooter: Bool) -> Int {
        verticalPadding * 2 + headerHeight + max(0, rows) * (rowHeight + rowGap)
            + (showsFooter ? footerHeight + rowGap : 0)
    }

    private static func panelHeight(body: Int) -> Int {
        panelPadding * 2 + panelLabelLine + panelSpacing + body
    }

    static var panelsHeight: Int {
        let value = panelValueSize + panelSpacing
        let fastest = panelHeight(body: value + panelNameLine + panelCaptionLine)
        let heats = panelHeight(body: value + panelBarHeight)
        let field = panelHeight(body: value + panelNoteHeight)
        return fastest + heats + field + panelGap * 2
    }

    static var fastestNameBoxWidth: Int { panelWidth - 2 * panelHorizontalPadding }

    static func fastestNameFit(naturalWidth: Int) -> TextFit {
        PublicFit.name(baseSize: NameSize.standings, naturalWidth: naturalWidth, boxWidth: fastestNameBoxWidth)
    }

    static func nameBoxWidth(levelLabelWidth: Int?) -> Int {
        let fixed = panelWidth + columnGap + rowPadding * 2 + rankWidth + carWidth + timeWidth * 2
        let level = levelLabelWidth.map { $0 + levelGap } ?? 0
        return max(0, contentWidth - fixed - level)
    }

    static func nameFit(naturalWidth: Int, boxWidth: Int) -> TextFit {
        PublicFit.name(baseSize: NameSize.standings, naturalWidth: naturalWidth, boxWidth: boxWidth)
    }
}

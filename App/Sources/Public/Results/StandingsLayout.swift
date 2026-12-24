enum StandingsLayout {
    static let contentWidth = 1792
    static let titleHeight = 128
    static let titleBoxWidth = 1100
    static let titleSize = 88
    static let verticalPadding = 36
    static let columnGap = 48
    static let panelWidth = 500
    static let headerHeight = 48
    static let rowHeight = 74
    static let rowGap = 6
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
    static let panelValueSize = 112

    static func contentHeight(rows: Int) -> Int {
        verticalPadding * 2 + headerHeight + max(0, rows) * (rowHeight + rowGap)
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

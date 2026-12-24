enum NowRacingLayout {
    static let headerHeight = 128
    static let stripHeight = 120
    static let bodyTopPadding = 40
    static let bodyBottomPadding = 28
    static let bodyHeight = 1080 - headerHeight - stripHeight - bodyTopPadding - bodyBottomPadding
    static let contentWidth = 1920 - 2 * 64
    static let rowHeight = 176
    static let rowSpacing = 20
    static let laneTabWidth = 176
    static let rowPadding = 44
    static let gap = 36
    static let carBoxWidth = 148
    static let photoWidth = 192
    static let chipWidth = 280

    static let laneNumberSize = 136
    static let carNumberSize = 72
    static let carLabelSize = PublicFit.label(requestedSize: 20)
    static let chipSize = 28
    static let detailSize = 30
    static let stripTitleSize = 40
    static let stripSize = 32
    static let stripRacerGap = 44
    static let stripTitleGap = 40

    static func nameBoxWidth(hasPhoto: Bool, hasChip: Bool) -> Int {
        var width = contentWidth - laneTabWidth - 2 * rowPadding - carBoxWidth - gap
        if hasPhoto { width -= PhotoSize(fittingWidth: photoWidth).width + gap }
        if hasChip { width -= chipWidth + gap }
        return width
    }

    static func stripNameBoxWidth(titleWidth: Int, racerCount: Int, numberWidth: Int) -> Int {
        guard racerCount > 0 else { return 0 }
        let available = contentWidth - titleWidth - stripTitleGap - (racerCount - 1) * stripRacerGap
        return max(0, available / racerCount - numberWidth - 8)
    }
}

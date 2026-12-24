enum HeatResultLayout {
    static let contentWidth = 1792
    static let titleHeight = 128
    static let titleBoxWidth = 1100
    static let titleSize = 88
    static let rowHeight = 176
    static let rowGap = 20
    static let topPadding = 40
    static let bottomPadding = 28
    static let placeBlockWidth = 176
    static let rowPadding = 44
    static let itemGap = 32
    static let laneBadge = 76
    static let photoWidth = 192
    static let placeSize = 132
    static let suffixSize = 40
    static let laneSize = 48
    static let captionSize = 30
    static let timeSize = 112
    static let winnerLabelSize = 28
    static let gapSize = 30
    static let trailingLineHeight = 36

    static func contentHeight(rows: Int) -> Int {
        let count = max(0, rows)
        return topPadding + bottomPadding + count * rowHeight + max(0, count - 1) * rowGap
    }

    static func nameBoxWidth(showsPhoto: Bool, timeColumnWidth: Int) -> Int {
        let items = showsPhoto ? 4 : 3
        let used =
            placeBlockWidth + rowPadding * 2 + laneBadge + (showsPhoto ? photoWidth : 0)
            + itemGap * (items - 1) + timeColumnWidth
        return max(0, contentWidth - used)
    }

    static func nameFit(naturalWidth: Int, boxWidth: Int) -> TextFit {
        PublicFit.name(baseSize: NameSize.heatResult, naturalWidth: naturalWidth, boxWidth: boxWidth)
    }
}

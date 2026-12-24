import DerbyCore

struct AwardCardLayout: Equatable {
    var winner: EntryID
    var photo: PhotoSize?
    var textWidth: Int
    var height: Int
}

enum DesignAwardsLayout {
    static let cardWidth = 880
    static let cardPadding = 32
    static let photoGap = 32
    static let photoWidth = 400
    static let captionSize = 30
    static let gridSpacing = 32
    static let sideMargin = 64
    static let verticalPadding = 40
    static let availableHeight = 1080 - SceneHeaderLayout.height - 2 * verticalPadding
    static let columns = 2
    private static let textHeight = 183

    static func cards(_ awards: [DecidedAward], photos: Set<EntryID>) -> [AwardCardLayout] {
        awards.map { award in
            let photo = photos.contains(award.winner) ? PhotoSize(fittingWidth: photoWidth) : nil
            let textWidth =
                cardWidth - 2 * cardPadding - (photo.map { $0.width + photoGap } ?? 0)
            let height = max(textHeight, photo?.height ?? 0) + 2 * cardPadding
            return AwardCardLayout(winner: award.winner, photo: photo, textWidth: textWidth, height: height)
        }
    }

    static func gridHeight(_ cards: [AwardCardLayout]) -> Int {
        let rows = stride(from: 0, to: cards.count, by: columns).map { start in
            cards[start..<min(start + columns, cards.count)].map(\.height).max() ?? 0
        }
        return rows.reduce(0, +) + gridSpacing * max(0, rows.count - 1)
    }
}

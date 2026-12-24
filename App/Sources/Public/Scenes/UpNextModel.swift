import DerbyCore

struct UpNextModel: Equatable {
    struct Card: Equatable {
        var lane: Int
        var entry: EntryID?
        var racerName: String?
        var carName: String?
        var carNumberText: String?
        var showsPhoto: Bool

        var isEmpty: Bool { racerName == nil }
    }

    struct Row: Equatable {
        var title: String
        var carNumbers: [String]
    }

    static let finishedText = "No more heats"
    static let comingCount = 5

    var heatTitle: String?
    var cards: [Card]
    var coming: [Row]

    static func make(
        heats: [SceneHeat], entries: [Entry], laneCount: Int, showPhotos: Bool, photos: some PhotoProvider
    ) -> UpNextModel {
        let queue = SceneHeat.queuedInOrder(heats)
        guard let next = queue.first else { return UpNextModel(heatTitle: nil, cards: [], coming: []) }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let placed = (0..<max(laneCount, next.lanes.count)).map { index -> (Int, Entry?) in
            let entry = index < next.lanes.count ? next.lanes[index].flatMap { byID[$0] } : nil
            return (index + 1, entry?.isActiveInLineup == true ? entry : nil)
        }
        let withPhoto = PhotoAvailability.shown(
            entries: placed.compactMap { $0.1?.id }, showPhotos: showPhotos, provider: photos)
        let cards = placed.map { lane, entry in
            Card(
                lane: lane, entry: entry?.id, racerName: entry?.racerName, carName: entry?.carName,
                carNumberText: entry?.carNumber.map { "#\($0)" },
                showsPhoto: entry.map { withPhoto.contains($0.id) } ?? false)
        }
        let coming = queue.dropFirst().prefix(comingCount).map { heat in
            Row(
                title: HeatNaming.name(of: heat, in: heats).title,
                carNumbers: heat.lanes.compactMap { $0.flatMap { byID[$0] } }
                    .filter(\.isActiveInLineup)
                    .compactMap { $0.carNumber.map { "#\($0)" } })
        }
        return UpNextModel(heatTitle: HeatNaming.name(of: next, in: heats).title, cards: cards, coming: Array(coming))
    }
}

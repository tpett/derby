import DerbyCore

struct NowRacingModel: Equatable {
    enum Chip: Equatable {
        case staged, ready, racing, finished

        var label: String {
            switch self {
            case .staged: "STAGED"
            case .ready: "READY"
            case .racing: "RACING"
            case .finished: "FINISHED"
            }
        }
    }

    struct Racer: Equatable {
        var name: String
        var carNumber: String?
    }

    enum Upcoming: Equatable {
        case heat(name: String, racers: [Racer])
        case lastHeat
    }

    struct Lane: Equatable {
        var lane: Int
        var entry: EntryID?
        var carNumber: String?
        var racerName: String?
        var carName: String?
        var levelName: String?
        var showsPhoto: Bool
        var chip: Chip?

        var isEmpty: Bool { racerName == nil }
        var emptyText: String { "Empty lane" }

        var detail: String {
            [carName, levelName].compactMap { $0 }.joined(separator: " · ")
        }
    }

    static let lastHeatText = "Last heat"

    var heatName: HeatName
    var lanes: [Lane]
    var upcoming: Upcoming

    static func make(
        heat: SceneHeat, heats: [SceneHeat], entries: [Entry], levels: [Level], laneCount: Int,
        reverseLaneOrder: Bool, hasTimerResult: Bool, showPhotos: Bool, photos: some PhotoProvider
    ) -> NowRacingModel {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let levelNames = Dictionary(
            levels.compactMap { level in level.id.map { ($0, level.name) } }, uniquingKeysWith: { first, _ in first })
        let chip = chip(status: heat.status, hasTimerResult: hasTimerResult)
        let placed = (0..<max(laneCount, heat.lanes.count)).map { index -> (Int, Entry?) in
            let entry = index < heat.lanes.count ? heat.lanes[index].flatMap { byID[$0] } : nil
            return (index + 1, entry?.isActiveInLineup == true ? entry : nil)
        }
        let withPhoto = PhotoAvailability.shown(
            entries: placed.compactMap { $0.1?.id }, showPhotos: showPhotos, provider: photos)
        let lanes = placed.map { lane, entry -> Lane in
            guard let entry else {
                return Lane(lane: lane, showsPhoto: false)
            }
            return Lane(
                lane: lane, entry: entry.id, carNumber: entry.carNumber.map(String.init),
                racerName: entry.racerName, carName: entry.carName,
                levelName: entry.class == .open ? "Open" : entry.levelID.flatMap { levelNames[$0] },
                showsPhoto: withPhoto.contains(entry.id), chip: chip)
        }
        let next = SceneHeat.queuedInOrder(heats).first { $0.id != heat.id }
        return NowRacingModel(
            heatName: HeatNaming.name(of: heat, in: heats),
            lanes: reverseLaneOrder ? lanes.reversed() : lanes,
            upcoming: next.map { upcoming($0, heats: heats, byID: byID) } ?? .lastHeat)
    }

    private static func chip(status: HeatStatus, hasTimerResult: Bool) -> Chip? {
        switch status {
        case .staged, .armed, .running:
            if hasTimerResult { return .finished }
            return status == .staged ? .staged : status == .armed ? .ready : .racing
        case .queued, .done, .voided:
            return nil
        }
    }

    private static func upcoming(_ heat: SceneHeat, heats: [SceneHeat], byID: [EntryID: Entry]) -> Upcoming {
        let racers = heat.lanes.compactMap { $0.flatMap { byID[$0] } }
            .filter(\.isActiveInLineup)
            .map { Racer(name: $0.racerName, carNumber: $0.carNumber.map(String.init)) }
        return .heat(name: HeatNaming.name(of: heat, in: heats).title, racers: racers)
    }
}

extension NowRacingModel.Lane {
    init(lane: Int, showsPhoto: Bool) {
        self.init(
            lane: lane, entry: nil, carNumber: nil, racerName: nil, carName: nil, levelName: nil,
            showsPhoto: showsPhoto, chip: nil)
    }
}

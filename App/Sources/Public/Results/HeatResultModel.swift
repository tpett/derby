import DerbyCore

struct HeatResultLane: Equatable {
    var lane: Int
    var car: PodiumCar
    var timeUs: Int?
    var outcome: LaneOutcome
}

struct HeatResultRow: Equatable {
    enum Trailing: Equatable {
        case winner
        case gap(String)
        case none
    }

    var lane: Int
    var car: PodiumCar
    var place: Int?
    var timeText: String
    var trailing: Trailing

    var isWinner: Bool { trailing == .winner }

    var accessibilityLabel: String {
        guard let place else { return "Lane \(lane), \(car.racerName), did not finish" }
        let base = "\(Ordinal.spoken(place)) place, lane \(lane), \(car.racerName), \(timeText) seconds"
        return isWinner ? base + ", winner" : base
    }
}

struct HeatResultModel: Equatable {
    var title: String
    var rows: [HeatResultRow]

    static func make(stage: HeatStage, number: Int, lanes: [HeatResultLane]) -> HeatResultModel {
        let finished = lanes.compactMap { lane -> (lane: HeatResultLane, time: Int, shown: Int)? in
            guard lane.outcome == .finished, let time = lane.timeUs, time >= 0 else { return nil }
            return (lane, time, RaceTimeText.hundredMicros(microseconds: time))
        }
        .sorted { ($0.time, $0.lane.lane) < ($1.time, $1.lane.lane) }
        let fastest = finished.first?.shown ?? 0

        let places = Scoring.places(
            in: finished.map { LaneResult(lane: $0.lane.lane, timeUs: $0.time, outcome: .finished) })
        let ranked = finished.map { entry -> HeatResultRow in
            let place = places[entry.lane.lane] ?? 1
            return HeatResultRow(
                lane: entry.lane.lane, car: entry.lane.car, place: place,
                timeText: RaceTimeText.fourDecimals(microseconds: entry.time),
                trailing: place == 1 ? .winner : .gap(RaceTimeText.gap(hundredMicros: entry.shown - fastest)))
        }
        let finishedLanes = Set(finished.map(\.lane.lane))
        let unfinished = lanes.filter { !finishedLanes.contains($0.lane) }
            .sorted { $0.lane < $1.lane }
            .map { HeatResultRow(lane: $0.lane, car: $0.car, place: nil, timeText: "DNF", trailing: .none) }
        return HeatResultModel(title: title(stage: stage, number: number), rows: ranked + unfinished)
    }

    private static func title(stage: HeatStage, number: Int) -> String {
        switch stage {
        case .main: "Heat \(number) results"
        case .runoff: "Run-off results"
        case .champion: "\(ChampionLabels.prefix)Heat \(number) results"
        case .championRunoff: "Champion run-off results"
        }
    }
}

public enum LaneEditWarning: Hashable, Sendable {
    case missesLane(EntryID, lane: Int)
    case repeatsLane(EntryID, lane: Int)

    public var entry: EntryID {
        switch self {
        case .missesLane(let entry, _), .repeatsLane(let entry, _): entry
        }
    }

    fileprivate var sortKey: (Int64, Int, Int) {
        switch self {
        case .missesLane(let entry, let lane): (entry.rawValue, lane, 0)
        case .repeatsLane(let entry, let lane): (entry.rawValue, lane, 1)
        }
    }
}

public enum LaneEdit {
    /// Problems the edit creates or worsens for the cars it touches, counted within the edited
    /// heat's own stage. A lane that was already missed or repeated warns again only when the
    /// edit makes it worse.
    public static func warnings(
        editing source: HeatLineup, to newLanes: [EntryID?], lineups: [HeatLineup], runs: [Run]
    ) -> [LaneEditWarning] {
        guard source.heat.counts else { return [] }
        let laneCount = max(source.lanes.count, newLanes.count)
        guard laneCount >= 1 else { return [] }
        let touched = Set((source.lanes + newLanes).compactMap { $0 })
        var replacement = source
        replacement.lanes = newLanes
        let afterEdit = lineups.map { $0.heat.id == source.heat.id ? replacement : $0 }
        let stage = source.heat.stage
        let before = coverage(touched, stage: stage, lineups: lineups, runs: runs)
        let after = coverage(touched, stage: stage, lineups: afterEdit, runs: runs)
        var found: [LaneEditWarning] = []
        for entry in touched {
            for lane in 1...laneCount {
                let was = before[entry]?[lane] ?? 0
                let current = after[entry]?[lane] ?? 0
                if current == 0, was > 0 {
                    found.append(.missesLane(entry, lane: lane))
                } else if current > 1, current > was {
                    found.append(.repeatsLane(entry, lane: lane))
                }
            }
        }
        return found.sorted { $0.sortKey < $1.sortKey }
    }

    private static let upcoming: Set<HeatStatus> = [.queued, .staged, .armed, .running]

    private static func coverage(
        _ entries: Set<EntryID>, stage: HeatStage, lineups: [HeatLineup], runs: [Run]
    ) -> [EntryID: [Int: Int]] {
        var covered: [EntryID: [Int: Int]] = [:]
        let counting = Scoring.countingRuns(runs: runs, heats: lineups.map(\.heat), stage: stage)
        for key in counting.keys where entries.contains(key.entry) {
            covered[key.entry, default: [:]][key.lane, default: 0] += 1
        }
        for lineup in lineups
        where lineup.heat.counts && lineup.heat.stage == stage && upcoming.contains(lineup.heat.status) {
            for (index, entry) in lineup.lanes.enumerated() {
                if let entry, entries.contains(entry) {
                    covered[entry, default: [:]][index + 1, default: 0] += 1
                }
            }
        }
        return covered
    }
}

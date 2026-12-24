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
    /// Lane problems the edit creates for the cars it touches. A problem that already existed
    /// before the edit is not reported again.
    public static func warnings(
        editing source: HeatLineup, to newLanes: [EntryID?], lineups: [HeatLineup], runs: [Run]
    ) -> [LaneEditWarning] {
        guard source.heat.counts, source.heat.stage == .main else { return [] }
        let touched = Set((source.lanes + newLanes).compactMap { $0 })
        let laneCount = max(source.lanes.count, newLanes.count)
        guard laneCount >= 1 else { return [] }
        var edited = source
        edited.lanes = newLanes
        let after = lineups.map { $0.heat.id == source.heat.id ? edited : $0 }
        let existing = problems(touched, laneCount: laneCount, lineups: lineups, runs: runs)
        return problems(touched, laneCount: laneCount, lineups: after, runs: runs)
            .subtracting(existing)
            .sorted { $0.sortKey < $1.sortKey }
    }

    private static let upcoming: Set<HeatStatus> = [.queued, .staged, .armed, .running]

    private static func problems(
        _ entries: Set<EntryID>, laneCount: Int, lineups: [HeatLineup], runs: [Run]
    ) -> Set<LaneEditWarning> {
        var covered: [EntryID: [Int: Int]] = [:]
        let counting = Scoring.countingRuns(runs: runs, heats: lineups.map(\.heat))
        for key in counting.keys where entries.contains(key.entry) {
            covered[key.entry, default: [:]][key.lane, default: 0] += 1
        }
        for lineup in lineups
        where lineup.heat.counts && lineup.heat.stage == .main && upcoming.contains(lineup.heat.status) {
            for (index, entry) in lineup.lanes.enumerated() {
                if let entry, entries.contains(entry) {
                    covered[entry, default: [:]][index + 1, default: 0] += 1
                }
            }
        }
        var found = Set<LaneEditWarning>()
        for entry in entries {
            for lane in 1...laneCount {
                switch covered[entry]?[lane] ?? 0 {
                case 0: found.insert(.missesLane(entry, lane: lane))
                case 1: break
                default: found.insert(.repeatsLane(entry, lane: lane))
                }
            }
        }
        return found
    }
}

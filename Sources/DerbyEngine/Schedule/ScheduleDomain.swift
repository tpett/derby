import DerbyCore
import DerbyStore

extension Level {
    init(record: LevelRecord) {
        self.init(
            id: record.id.map(LevelID.init), name: record.name, sortOrder: record.sortOrder,
            enabled: record.enabled)
    }
}

extension Run {
    init(record: RunRecord) {
        self.init(
            heatID: Int(record.heatID), attempt: record.attempt, lane: record.lane,
            entryID: EntryID(record.entryID), timeUs: record.timeUs, outcome: record.outcome,
            acceptedAt: record.acceptedAt?.microsecondsSinceEpoch)
    }
}

enum ScheduleDomain {
    static func lineups(
        heats: [HeatRecord], lanes: [HeatLaneRecord], runs: [RunRecord], laneCount: Int
    ) -> [HeatLineup] {
        let accepted = Set(runs.filter { $0.acceptedAt != nil }.map(\.heatID))
        let lanesByHeat = Dictionary(grouping: lanes, by: \.heatID)
        return heats.map { heat in
            let placed = lanesByHeat[heat.id!] ?? []
            var row = [EntryID?](repeating: nil, count: max(laneCount, placed.map(\.lane).max() ?? 0))
            for lane in placed { row[lane.lane - 1] = EntryID(lane.entryID) }
            return HeatLineup(
                heat: Heat(
                    id: Int(heat.id!), stage: heat.stage, kind: heat.kind, sequence: heat.sequence,
                    counts: heat.counts, status: heat.status,
                    hasAcceptedRuns: accepted.contains(heat.id!)),
                groupKey: heat.groupKey, lanes: row)
        }
    }
}

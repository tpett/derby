import DerbyCore
import DerbyStore

public struct ScheduledHeat: Sendable, Equatable, Identifiable {
    public var id: Int
    public var stage: HeatStage
    public var groupKey: String
    public var sequence: Int
    public var kind: HeatKind
    public var counts: Bool
    public var status: HeatStatus
    /// `lanes[0]` is lane 1. A lane nobody was placed in is nil.
    public var lanes: [EntryID?]

    public init(
        id: Int, stage: HeatStage, groupKey: String, sequence: Int, kind: HeatKind, counts: Bool,
        status: HeatStatus, lanes: [EntryID?]
    ) {
        self.id = id
        self.stage = stage
        self.groupKey = groupKey
        self.sequence = sequence
        self.kind = kind
        self.counts = counts
        self.status = status
        self.lanes = lanes
    }
}

public struct ScheduleSnapshot: Sendable, Equatable {
    public var seed: UInt64?
    public var heats: [ScheduledHeat]

    init(state: ScheduleState, laneCount: Int) {
        seed = state.schedule?.seed
        let lanesByHeat = Dictionary(grouping: state.lanes, by: \.heatID)
        heats = state.heats.map { heat in
            let placed = lanesByHeat[heat.id!] ?? []
            var lanes = [EntryID?](
                repeating: nil, count: max(laneCount, placed.map(\.lane).max() ?? 0))
            for lane in placed { lanes[lane.lane - 1] = EntryID(lane.entryID) }
            return ScheduledHeat(
                id: Int(heat.id!), stage: heat.stage, groupKey: heat.groupKey,
                sequence: heat.sequence, kind: heat.kind, counts: heat.counts,
                status: heat.status, lanes: lanes)
        }
    }
}

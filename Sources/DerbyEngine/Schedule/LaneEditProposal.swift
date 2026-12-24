import DerbyCore
import DerbyStore

/// An edit with warnings, bound to the stored schedule it was computed from: `confirm` applies
/// exactly `lanes` to `heatID`, and only while that schedule is unchanged.
public struct LaneEditProposal: Sendable, Equatable {
    public let heatID: Int
    public let lanes: [EntryID?]
    public let warnings: [LaneEditWarning]
    let baseline: LaneEditBaseline
    let allowedStatuses: Set<HeatStatus>
}

public enum LaneEditResult: Sendable, Equatable {
    case applied
    /// Nothing was written. Pass the proposal to `confirm` once the operator approves it.
    case needsConfirmation(LaneEditProposal)
}

struct LaneEditBaseline: Sendable, Equatable {
    var heats: [HeatRecord]
    var lanes: [HeatLaneRecord]
    var runs: [RunRecord]
    var laneCount: Int
}

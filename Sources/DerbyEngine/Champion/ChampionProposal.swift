import DerbyCore

/// A champion build that needs the Race Judge's approval because a level is unsettled. It is bound
/// to the exact selection shown and the heats it would replace; `confirm` builds only while both
/// still hold.
public struct ChampionProposal: Sendable, Equatable {
    public let selection: FinalistSelection
    public let seed: UInt64
    let replaces: [Int]
    let racedHeatIDs: [Int]
    let laneCount: Int
}

public struct ChampionBuild: Sendable, Equatable {
    public var seed: UInt64
    public var heatIDs: [Int]
    public var finalists: [Finalist]
    /// Unraced champion heats this build deleted.
    public var replacedHeatIDs: [Int]
    /// Raced champion heats this build voided; their runs are kept.
    public var voidedHeatIDs: [Int]
}

public enum ChampionBuildResult: Sendable, Equatable {
    case built(ChampionBuild)
    /// Nothing was written. Pass the proposal to `confirm` once the operator approves it.
    case needsConfirmation(ChampionProposal)
}

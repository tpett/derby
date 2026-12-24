import DerbyCore

/// A champion build that needs the Race Judge's approval because a level is unsettled. It is bound
/// to the exact selection shown and the heats it would replace; `confirm` builds only while both
/// still hold.
public struct ChampionProposal: Sendable, Equatable {
    public let selection: FinalistSelection
    public let seed: UInt64
    let replaces: [Int]
    let racedHeatIDs: [Int]
    let voidedHeatIDs: [Int]
    let laneCount: Int

    /// Existing champion heats with no accepted run; confirming deletes them, voided ones included.
    public var heatsToDelete: [Int] { replaces.filter { !racedHeatIDs.contains($0) } }
    /// Raced champion heats that confirming voids. Their runs are kept.
    public var heatsToVoid: [Int] { racedHeatIDs.filter { !voidedHeatIDs.contains($0) } }
    /// Raced champion heats that are already voided and stay stored as they are.
    public var heatsAlreadyVoided: [Int] { racedHeatIDs.filter { voidedHeatIDs.contains($0) } }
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

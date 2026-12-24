import DerbyCore

public enum RerunOutcome: Sendable, Equatable {
    /// An Armed or Running heat went back to Staged; its unaccepted runs are in the audit history.
    case aborted
    /// A Staged heat's pending result was cleared; the heat stays Staged.
    case discardedPending
    case newHeat(Int)
}

public struct LaneSwapOutcome: Sendable, Equatable {
    /// Cars left with two runs in one lane and none in another.
    public var needsMakeUp: [MakeUpNeed]
    /// The counting one-off heats created for them; empty unless they were asked for.
    public var makeUpHeats: [Int]

    public init(needsMakeUp: [MakeUpNeed], makeUpHeats: [Int]) {
        self.needsMakeUp = needsMakeUp
        self.makeUpHeats = makeUpHeats
    }
}

public enum LaneSwapResult: Sendable, Equatable {
    case applied(LaneSwapOutcome)
    /// Nothing was written. Pass the proposal to `confirm` once the operator approves it.
    case needsConfirmation(LaneEditProposal)
}

/// A jumped-rail or Disabled prompt bound to the stored state it was computed from: `confirm`
/// applies exactly `prompt`, and only while that state is unchanged.
public struct RunPromptProposal: Sendable, Equatable {
    public let heatID: Int
    public let prompt: RunPrompt
    let baseline: CorrectionBaseline
}

public struct RunPromptOutcome: Sendable, Equatable {
    public var removed: EntryID?
    public var rerun: RerunOutcome?

    public init(removed: EntryID?, rerun: RerunOutcome?) {
        self.removed = removed
        self.rerun = rerun
    }
}

public struct ReinstateOutcome: Sendable, Equatable {
    /// The lanes in upcoming heats the car fills again.
    public var refilledLanes: [LaneRef]
    /// The make-up heats created; empty unless they were asked for.
    public var makeUpHeats: [Int]
}

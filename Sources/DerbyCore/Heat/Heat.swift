public enum HeatStatus: String, Sendable, Hashable, CaseIterable {
    case queued, staged, armed, running, done, voided

    public var isActive: Bool { self == .staged || self == .armed || self == .running }
}

public enum HeatStage: String, Sendable, Hashable {
    case main, runoff, champion
    case championRunoff = "champion_runoff"
}

public enum HeatKind: String, Sendable, Hashable {
    case scheduled
    case oneOff = "one_off"
}

public enum LaneOutcome: String, Sendable, Hashable {
    case finished, dnf
    case jumpedRail = "jumped_rail"
    case disabled
}

public struct LaneResult: Sendable, Hashable {
    public var lane: Int
    public var timeUs: Int?
    public var outcome: LaneOutcome

    public init(lane: Int, timeUs: Int?, outcome: LaneOutcome) {
        self.lane = lane
        self.timeUs = timeUs
        self.outcome = outcome
    }
}

public struct PendingResult: Sendable, Hashable {
    public enum Source: String, Sendable, Hashable {
        case timer, manual
    }

    public var source: Source
    public var lanes: [LaneResult]

    public init(source: Source, lanes: [LaneResult]) {
        self.source = source
        self.lanes = lanes
    }
}

public struct Heat: Sendable, Hashable {
    public var id: Int
    public var stage: HeatStage
    public var kind: HeatKind
    public var sequence: Int
    public var counts: Bool
    public var status: HeatStatus
    public var pending: PendingResult?
    public var hasAcceptedRuns: Bool

    public init(
        id: Int, stage: HeatStage = .main, kind: HeatKind = .scheduled, sequence: Int,
        counts: Bool = true, status: HeatStatus = .queued, pending: PendingResult? = nil,
        hasAcceptedRuns: Bool = false
    ) {
        self.id = id
        self.stage = stage
        self.kind = kind
        self.sequence = sequence
        self.counts = counts
        self.status = status
        self.pending = pending
        self.hasAcceptedRuns = hasAcceptedRuns
    }
}

/// Operator commands name a heat; timer events apply to whichever heat is active.
public enum HeatInput: Sendable, Hashable {
    case stage(heat: Int)
    case unstage(heat: Int)
    case arm(heat: Int)
    case disarm(heat: Int)
    case abort(heat: Int)
    case acceptPending(heat: Int)
    case acceptTyped(heat: Int, lanes: [LaneResult])
    case saveTyped(heat: Int, lanes: [LaneResult])
    case void(heat: Int)
    case restore(heat: Int)
    case timerGateOpened
    case timerResult(lanes: [LaneResult])
    case crashRestore
}

public enum HeatWarning: Sendable, Hashable {
    case unknownHeat(Int)
    case illegalTransition(from: HeatStatus)
    case anotherHeatInProgress(Int)
    case noPendingResult
    case resultDiscardedBeforeArmed
    case resultIgnoredNotArmed
    case gateIgnoredNotArmed
    case duplicateResultKeptFirst
}

public struct HeatBoard: Sendable, Hashable {
    public var heats: [Heat]

    public init(heats: [Heat]) {
        self.heats = heats
    }

    public func heat(_ id: Int) -> Heat? {
        heats.first { $0.id == id }
    }

    /// The first Queued heat by sequence. Derived, never a status.
    public var next: Heat? {
        heats.filter { $0.status == .queued }.min { $0.sequence < $1.sequence }
    }

    public var activeHeat: Heat? {
        heats.first { $0.status.isActive }
    }
}

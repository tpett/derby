public enum SimulatorFault: Sendable, Hashable {
    /// The lane is armed but the timer reports it blank.
    case missingLane(Int)
    /// The gate opens but no result ever arrives.
    case noResult
    /// The result is sent twice.
    case duplicateResult
    /// A stale result arrives on `reset()`, before the heat is armed.
    case earlyResult
    /// The timer never reports `gateOpened`.
    case noGateEvent
    /// The timer drops off during the race and sends no result.
    case disconnect
}

public struct SimulatorConfiguration: Sendable {
    public var seed: UInt64
    public var faults: Set<SimulatorFault>
    public var supportsForceEnd: Bool
    /// Microseconds.
    public var baseTime: Int
    /// Each time is `baseTime` plus or minus up to this many microseconds.
    public var jitter: Int

    public init(
        seed: UInt64 = 1,
        faults: Set<SimulatorFault> = [],
        supportsForceEnd: Bool = true,
        baseTime: Int = 3_000_000,
        jitter: Int = 250_000
    ) {
        self.seed = seed
        self.faults = faults
        self.supportsForceEnd = supportsForceEnd
        self.baseTime = baseTime
        self.jitter = jitter
    }
}

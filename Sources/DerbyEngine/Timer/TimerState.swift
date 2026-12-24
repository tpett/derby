import DerbyCore
import DerbyStore
import DerbyTimer

public enum TimerConnection: Equatable, Sendable {
    case detached
    case connected(model: String?)
    /// The engine is retrying every two seconds.
    case disconnected(reason: String?)
}

public enum TimerWarning: Equatable, Sendable {
    case heat(HeatWarning)
    /// Shown, never saved: no car, so no run to attach it to.
    case timeInEmptyLane(lane: Int, timeUs: Int)
    case unmappedSensor(Int)
    case storeFailure(String)
    /// The stored timer settings are unreadable; the identity lane mapping and default timeout apply until they are edited.
    case invalidTimerSettings
    /// The timer sent a line the chosen profile could not read; nothing was derived from it.
    case unreadableLine(String)
}

public struct TimerNotice: Equatable, Sendable {
    public var at: Timestamp
    public var warning: TimerWarning
}

/// What Race Control and Timer & Display show about the timer.
public struct TimerState: Equatable, Sendable {
    public var connection: TimerConnection = .detached
    /// Newest last, capped at `TimerState.noticeLimit`.
    public var notices: [TimerNotice] = []
    public var testRunActive = false
    /// The latest result of a test run, in the timer's own sensor numbers.
    public var testRunResults: [DerbyTimer.LaneResult] = []
    /// Set when a Running heat has had no result for the timeout; the operator chooses what next.
    public var noResultHeat: Int64?
    public var supportsForceEnd = false

    public static let noticeLimit = 100

    public init() {}
}

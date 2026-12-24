import Foundation

public enum Direction: Sendable, Hashable {
    case outbound
    case inbound
}

public struct LaneResult: Sendable, Hashable {
    /// The timer's own lane or sensor number; the engine maps it to a track lane.
    public let lane: Int
    /// Microseconds; nil if the timer gave none.
    public let time: Int?
    /// nil if the timer gave none.
    public let place: Int?

    public init(lane: Int, time: Int?, place: Int?) {
        self.lane = lane
        self.time = time
        self.place = place
    }
}

public enum TimerEvent: Sendable, Hashable {
    case connected(model: String?)
    case disconnected(reason: String?)
    /// Not all timers report this.
    case gateOpened
    case result([LaneResult])
    case raw(direction: Direction, bytes: Data)
    /// A line the parser could not read; nothing was derived from it.
    case unreadable(String)
}

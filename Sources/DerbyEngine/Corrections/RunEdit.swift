import DerbyCore

public struct RunEdit: Sendable, Equatable {
    public var lane: Int
    public var time: String
    public var outcome: LaneOutcome

    public init(lane: Int, time: String, outcome: LaneOutcome) {
        self.lane = lane
        self.time = time
        self.outcome = outcome
    }
}

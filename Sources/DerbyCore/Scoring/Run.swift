public struct Run: Sendable, Hashable {
    public var heatID: Int
    public var attempt: Int
    public var lane: Int
    public var entryID: EntryID
    public var timeUs: Int?
    public var outcome: LaneOutcome
    /// `nil` for a pending result.
    public var acceptedAt: Int64?

    public init(
        heatID: Int, attempt: Int, lane: Int, entryID: EntryID, timeUs: Int?,
        outcome: LaneOutcome, acceptedAt: Int64?
    ) {
        self.heatID = heatID
        self.attempt = attempt
        self.lane = lane
        self.entryID = entryID
        self.timeUs = timeUs
        self.outcome = outcome
        self.acceptedAt = acceptedAt
    }

    /// Only a finished run with a non-negative time has a usable time.
    public var finishedTimeUs: Int? {
        guard outcome == .finished, let timeUs, timeUs >= 0 else { return nil }
        return timeUs
    }
}

public struct CountingKey: Sendable, Hashable {
    public var entry: EntryID
    public var stage: HeatStage
    public var lane: Int

    public init(entry: EntryID, stage: HeatStage, lane: Int) {
        self.entry = entry
        self.stage = stage
        self.lane = lane
    }
}

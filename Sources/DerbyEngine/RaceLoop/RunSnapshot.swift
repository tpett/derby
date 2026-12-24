import DerbyCore
import DerbyStore

/// One stored run, accepted or still waiting for the operator.
public struct RunSnapshot: Sendable, Equatable {
    public var heatID: Int
    public var attempt: Int
    public var lane: Int
    public var entry: EntryID
    /// Nil when the timer gave no time or the car did not finish.
    public var timeUs: Int?
    public var outcome: LaneOutcome
    public var source: PendingResult.Source
    public var isAccepted: Bool

    init(record: RunRecord) {
        heatID = Int(record.heatID)
        attempt = record.attempt
        lane = record.lane
        entry = EntryID(record.entryID)
        timeUs = record.timeUs
        outcome = record.outcome
        source = record.source
        isAccepted = record.acceptedAt != nil
    }
}

import DerbyCore
import DerbyStore

public struct RunOffRoundInfo: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var entries: [EntryID]
    public var heatIDs: [Int]
    public var method: LaneAssignmentMethod
    /// Reproduces a random draw; nil for the Race Judge's choice.
    public var seed: UInt64?
    public var status: RunOffRoundStatus
}

/// Ties an award or the finalist cut depends on, and every run-off built so far. A stale round
/// is listed so it can be skipped, but ranking ignores it.
public struct RunOffSnapshot: Sendable, Equatable {
    public var ties: [RunOffTie]
    public var rounds: [RunOffRoundInfo]

    static func make(
        levels: [Level], entries: [Entry], runs: [Run], heats: [Heat],
        stored: [StoredRunOffRound], champion: Set<EntryID>, settings: Settings
    ) -> RunOffSnapshot {
        let report = RunOffReport.make(
            levels: levels, entries: entries, runs: runs, heats: heats,
            rounds: stored.map(\.round), champion: champion, settings: settings)
        return RunOffSnapshot(
            ties: report.ties,
            rounds: zip(stored, report.rounds).map { round, report in
                RunOffRoundInfo(
                    id: round.record.id!, entries: round.entries, heatIDs: round.heatIDs,
                    method: round.record.method, seed: round.record.seed, status: report.status)
            })
    }
}

extension Heat {
    init(record: HeatRecord) {
        self.init(
            id: Int(record.id!), stage: record.stage, kind: record.kind, sequence: record.sequence,
            counts: record.counts, status: record.status)
    }
}

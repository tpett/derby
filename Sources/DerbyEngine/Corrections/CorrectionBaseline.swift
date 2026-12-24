import DerbyCore
import DerbyStore

/// Everything one correction reads, so a proposal can later be checked against the stored state
/// it was computed from.
struct CorrectionBaseline: Sendable, Equatable {
    let heatID: Int
    var heats: [HeatRecord]
    var lanes: [HeatLaneRecord]
    var runs: [RunRecord]
    /// Only the cars that raced in the heat.
    var entries: [EntryRecord]
    var laneCount: Int
    /// Jumped rails of results the operator discarded or aborted on a prompt; those runs are gone
    /// from `runs` but still count towards a second jumped rail.
    var retriedJumps: [Run]

    static let retryNote = "retried-after-prompt"

    static func load(heat id: Int, in tx: AuditTransaction) throws -> CorrectionBaseline {
        try CorrectionBaseline(
            heatID: id, heats: tx.heatRecords(), lanes: tx.heatLaneRecords(), runs: tx.runRecords(),
            allEntries: tx.entryRecords(), laneCount: tx.settingsRecord().settings.laneCount,
            audit: tx.runAuditEntries(command: RaceEngine.promptCommand))
    }

    static func load(heat id: Int, from store: EventStore, laneCount: Int) throws
        -> CorrectionBaseline
    {
        let schedule = try store.loadScheduleState()
        return try CorrectionBaseline(
            heatID: id, heats: schedule.heats, lanes: schedule.lanes,
            runs: store.loadRunRecords(), allEntries: store.loadEntryRecords(),
            laneCount: laneCount, audit: store.runAuditEntries(command: RaceEngine.promptCommand))
    }

    private init(
        heatID: Int, heats: [HeatRecord], lanes: [HeatLaneRecord], runs: [RunRecord],
        allEntries: [EntryRecord], laneCount: Int, audit: [AuditEntryRecord]
    ) {
        self.heatID = heatID
        self.heats = heats
        self.lanes = lanes
        self.runs = runs
        self.laneCount = laneCount
        let racers = Set(lanes.filter { $0.heatID == Int64(heatID) }.map(\.entryID))
        entries = allEntries.filter { racers.contains($0.id!) }
        retriedJumps = audit.compactMap { Self.retriedJump($0.reason) }
    }

    var record: HeatRecord? { heats.first { $0.id == Int64(heatID) } }

    var lineup: HeatLineup? {
        guard let record else { return nil }
        let own = runs.filter { $0.heatID == record.id }
        let unaccepted = own.filter { $0.acceptedAt == nil }
        let pending = unaccepted.first.map { first in
            PendingResult(
                source: first.source,
                lanes: unaccepted.map {
                    LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: $0.outcome)
                })
        }
        let placed = lanes.filter { $0.heatID == record.id }
        var row = [EntryID?](repeating: nil, count: max(laneCount, placed.map(\.lane).max() ?? 0))
        for lane in placed { row[lane.lane - 1] = EntryID(lane.entryID) }
        return HeatLineup(
            heat: Heat(
                id: heatID, stage: record.stage, kind: record.kind, sequence: record.sequence,
                counts: record.counts, status: record.status, pending: pending,
                hasAcceptedRuns: own.contains { $0.acceptedAt != nil }),
            groupKey: record.groupKey, lanes: row)
    }

    var nextSequence: Int {
        RaceEngine.nextSequence(in: heats)
    }

    func isPresent(_ entry: EntryID) -> Bool {
        entries.first { $0.id == entry.rawValue }.map { $0.withdrawnAt == nil && $0.removedAt == nil }
            ?? false
    }

    /// Lanes of the heat's result that call for a prompt: the pending result, or the latest
    /// accepted one while it still counts.
    func prompts() throws -> [RunPrompt] {
        guard let source = lineup else { throw EngineError.heatNotFound(Int64(heatID)) }
        let status = source.heat.status
        guard [.staged, .armed, .running, .done].contains(status) else {
            throw EngineError.correctionRefused(.noResultToReview(status))
        }
        let own = runs.filter { $0.heatID == Int64(heatID) }
        let reviewed: [RunRecord]
        if let pending = own.filter({ $0.acceptedAt == nil }).map(\.attempt).max() {
            reviewed = own.filter { $0.acceptedAt == nil && $0.attempt == pending }
        } else if let latest = own.map(\.attempt).max() {
            reviewed = own.filter { $0.attempt == latest }
        } else {
            throw EngineError.correctionRefused(.noResultToReview(status))
        }
        let all = runs.map(Run.init(record:))
        let counting =
            source.heat.counts
            ? Scoring.countingRuns(
                runs: all, heats: heats.map(plainHeat), stage: source.heat.stage)
            : nil
        let result = reviewed.compactMap { run -> LaneResult? in
            guard source.lanes.indices.contains(run.lane - 1),
                source.lanes[run.lane - 1] == EntryID(run.entryID), isPresent(EntryID(run.entryID))
            else { return nil }
            if run.acceptedAt != nil, let counting,
                counting[CountingKey(entry: EntryID(run.entryID), stage: source.heat.stage, lane: run.lane)]
                    != Run(record: run)
            {
                return nil
            }
            return LaneResult(lane: run.lane, timeUs: run.timeUs, outcome: run.outcome)
        }
        let under = Set(reviewed.map(\.id))
        let history = runs.filter { !under.contains($0.id) }.map(Run.init(record:)) + retriedJumps
        do {
            return try Corrections.prompts(
                for: source, result: result, history: history, sequence: nextSequence)
        } catch let error as CorrectionError {
            throw EngineError.correctionRefused(error)
        }
    }

    private func plainHeat(_ record: HeatRecord) -> Heat {
        Heat(
            id: Int(record.id!), stage: record.stage, kind: record.kind, sequence: record.sequence,
            counts: record.counts, status: record.status)
    }

    private static func retriedJump(_ reason: String?) -> Run? {
        guard let reason else { return nil }
        var fields: [Substring: Substring] = [:]
        for token in reason.split(separator: " ") {
            let pair = token.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[pair[0]] = pair[1] }
        }
        guard fields["note"] == Substring(retryNote), fields["outcome"] == "jumped_rail",
            let heat = fields["heat"].flatMap({ Int($0) }),
            let entry = fields["entry"].flatMap({ Int64($0) }),
            let attempt = fields["attempt"].flatMap({ Int($0) }),
            let lane = fields["lane"].flatMap({ Int($0) })
        else { return nil }
        return Run(
            heatID: heat, attempt: attempt, lane: lane, entryID: EntryID(entry), timeUs: nil,
            outcome: .jumpedRail, acceptedAt: nil)
    }
}

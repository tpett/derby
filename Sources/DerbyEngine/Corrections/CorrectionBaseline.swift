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

    static func load(heat id: Int, in tx: AuditTransaction) throws -> CorrectionBaseline {
        try CorrectionBaseline(
            heatID: id, heats: tx.heatRecords(), lanes: tx.heatLaneRecords(), runs: tx.runRecords(),
            allEntries: tx.entryRecords(), laneCount: tx.settingsRecord().settings.laneCount)
    }

    static func load(heat id: Int, from store: EventStore, laneCount: Int) throws
        -> CorrectionBaseline
    {
        let schedule = try store.loadScheduleState()
        return try CorrectionBaseline(
            heatID: id, heats: schedule.heats, lanes: schedule.lanes,
            runs: store.loadRunRecords(), allEntries: store.loadEntryRecords(),
            laneCount: laneCount)
    }

    private init(
        heatID: Int, heats: [HeatRecord], lanes: [HeatLaneRecord], runs: [RunRecord],
        allEntries: [EntryRecord], laneCount: Int
    ) {
        self.heatID = heatID
        self.heats = heats
        self.lanes = lanes
        self.runs = runs
        self.laneCount = laneCount
        let racers = Set(lanes.filter { $0.heatID == Int64(heatID) }.map(\.entryID))
        entries = allEntries.filter { racers.contains($0.id!) }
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
        let discarded = entries.flatMap { entry in
            (0..<entry.discardedJumpedRails).map {
                Run(
                    heatID: 0, attempt: $0, lane: 0, entryID: EntryID(entry.id!), timeUs: nil,
                    outcome: .jumpedRail, acceptedAt: nil)
            }
        }
        let history = runs.filter { !under.contains($0.id) }.map(Run.init(record:)) + discarded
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
}

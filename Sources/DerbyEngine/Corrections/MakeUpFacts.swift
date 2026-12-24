import DerbyCore
import DerbyStore

/// The stored state make-up and reinstate plans are computed from.
struct MakeUpFacts {
    var heats: [HeatRecord]
    var lanes: [HeatLaneRecord]
    var runs: [RunRecord]
    var settings: Settings
    var racingLevels: Set<LevelID>
    var scheduleBuilt: Bool

    static func load(in tx: AuditTransaction) throws -> MakeUpFacts {
        MakeUpFacts(
            heats: try tx.heatRecords(), lanes: try tx.heatLaneRecords(), runs: try tx.runRecords(),
            settings: try tx.settingsRecord().settings,
            racingLevels: Set(
                try tx.levelRecords().filter(\.enabled).compactMap { $0.id.map(LevelID.init) }),
            scheduleBuilt: !(try tx.scheduleRecords().isEmpty))
    }

    @MainActor
    static func load(from engine: RaceEngine) throws -> MakeUpFacts {
        let state = try engine.store.loadScheduleState()
        return MakeUpFacts(
            heats: state.heats, lanes: state.lanes, runs: try engine.store.loadRunRecords(),
            settings: engine.snapshot.settings,
            racingLevels: Set(engine.snapshot.levels.filter(\.enabled).compactMap(\.id)),
            scheduleBuilt: state.schedule != nil)
    }

    /// Why this car cannot get make-ups, if it cannot.
    func blocker(for entry: Entry) -> EngineError? {
        let placed =
            entry.class == .open
            ? settings.openClassEnabled : entry.levelID.map(racingLevels.contains) == true
        guard placed, entry.isSchedulable(weightLimit: settings.weightLimit),
            Corrections.groupKey(for: entry, grouping: settings.grouping) != nil
        else { return .entryNotSchedulable(entry.id) }
        return scheduleBuilt ? nil : .scheduleNotBuilt
    }

    private var lineups: [HeatLineup] {
        ScheduleDomain.lineups(heats: heats, lanes: lanes, runs: runs, laneCount: settings.laneCount)
    }

    private var firstSequence: Int { (heats.map(\.sequence).max() ?? 0) + 1 }

    func makeUps(for entry: Entry) throws -> [PlannedHeat] {
        if let blocker = blocker(for: entry) { throw blocker }
        return try Corrections.makeUps(
            for: entry.id, groupKey: Corrections.groupKey(for: entry, grouping: settings.grouping)!,
            laneCount: settings.laneCount, runs: runs.map(Run.init(record:)), lineups: lineups,
            firstSequence: firstSequence)
    }

    func reinstate(_ entry: Entry) throws -> ReinstatePlan {
        let groupKey = Corrections.groupKey(for: entry, grouping: settings.grouping) ?? "official"
        let plan = try Corrections.reinstate(
            entry.id, groupKey: groupKey, laneCount: settings.laneCount,
            runs: runs.map(Run.init(record:)), lineups: lineups, firstSequence: firstSequence)
        guard blocker(for: entry) == nil else {
            return ReinstatePlan(refilledLanes: plan.refilledLanes, makeUps: [])
        }
        return plan
    }
}

extension RaceEngine {
    /// Nothing is made when the car cannot be scheduled or no schedule was built.
    nonisolated static func scheduleMakeUps(for record: EntryRecord, in tx: AuditTransaction) throws
        -> [Int]
    {
        let facts = try MakeUpFacts.load(in: tx)
        let entry = Entry(record: record)
        guard facts.blocker(for: entry) == nil else { return [] }
        return try insert(try facts.makeUps(for: entry), in: tx)
    }

    /// Runs are kept and still count; the car only gets heats for the lanes it has no run or
    /// upcoming heat for.
    nonisolated static func makeUpsForGroupChange(
        from old: EntryRecord, to new: EntryRecord, in tx: AuditTransaction
    ) throws -> [Int] {
        guard old.levelID != new.levelID || old.class != new.class else { return [] }
        return try scheduleMakeUps(for: new, in: tx)
    }

    nonisolated static func insert(_ planned: [PlannedHeat], in tx: AuditTransaction) throws -> [Int] {
        try planned.map { Int(try insert($0, sequence: $0.sequence, scheduleID: nil, in: tx)) }
    }

    /// Later heats move down one place, so the new heat is the next one raced.
    nonisolated static func makeRoomForNextHeat(in tx: AuditTransaction) throws -> Int {
        let heats = try tx.heatRecords()
        let sequence = nextSequence(in: heats)
        for heat in heats.reversed() where heat.sequence >= sequence {
            try resequence(heat, to: heat.sequence + 1, in: tx)
        }
        return sequence
    }

    nonisolated static func nextSequence(in heats: [HeatRecord]) -> Int {
        heats.filter { $0.status == .queued }.map(\.sequence).min()
            ?? (heats.map(\.sequence).max() ?? 0) + 1
    }
}

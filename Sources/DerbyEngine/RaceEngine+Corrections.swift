import DerbyCore
import DerbyStore

extension RaceEngine {
    /// Corrects one accepted run in place. The run keeps its row and its `accepted_at`; the audit
    /// rows hold the values before and after.
    public func editRun(heat id: Int, lane: Int, time: String, outcome: LaneOutcome) throws {
        try execute("edit-run") { tx in
            try Self.edit(
                heat: id, RunEdit(lane: lane, time: time, outcome: outcome), in: tx)
        }
    }

    /// Several lanes of one heat in one transaction: if any lane is refused, none is written.
    public func editRuns(heat id: Int, edits: [RunEdit]) throws {
        try execute("edit-runs") { tx in
            var seen = Set<Int>()
            for edit in edits where !seen.insert(edit.lane).inserted {
                throw EngineError.invalidLaneResult(lane: edit.lane, .duplicateLane)
            }
            for edit in edits { try Self.edit(heat: id, edit, in: tx) }
        }
    }

    private nonisolated static func edit(heat id: Int, _ edit: RunEdit, in tx: AuditTransaction)
        throws
    {
        guard try tx.heatRecord(id: Int64(id)) != nil else {
            throw EngineError.heatNotFound(Int64(id))
        }
        let accepted = try tx.runRecords().filter {
            $0.heatID == Int64(id) && $0.lane == edit.lane && $0.acceptedAt != nil
        }
        guard let run = accepted.max(by: { $0.attempt < $1.attempt }) else {
            throw EngineError.runNotFound(heat: id, lane: edit.lane)
        }
        let corrected = try TypedResultValidator.validate(
            [TypedLaneResult(lane: edit.lane, time: edit.time, outcome: edit.outcome)],
            occupied: [edit.lane: run.entryID], laneCount: try tx.settingsRecord().settings.laneCount)[0]
        var changes: [FieldChange] = []
        if run.timeUs != corrected.timeUs {
            changes.append(
                FieldChange(
                    field: "time_us", old: run.timeUs.map(String.init),
                    new: corrected.timeUs.map(String.init)))
        }
        if run.outcome != corrected.outcome {
            changes.append(
                FieldChange(
                    field: "outcome", old: run.outcome.rawValue, new: corrected.outcome.rawValue))
        }
        guard !changes.isEmpty else { return }
        var edited = run
        edited.timeUs = corrected.timeUs
        edited.outcome = corrected.outcome
        try tx.update(edited, changes: changes, reason: nil)
    }

    /// A Queued or Done heat. Its runs stay stored and stop counting.
    public func voidHeat(_ id: Int) throws {
        try execute("void-heat") { tx in
            try HeatTransition.reduce(.void(heat: id), heat: id, in: tx).commitStatuses(in: tx)
        }
    }

    /// Back to Done when the heat has accepted runs, otherwise to Queued.
    public func restoreHeat(_ id: Int) throws {
        try execute("restore-heat") { tx in
            try HeatTransition.reduce(.restore(heat: id), heat: id, in: tx).commitStatuses(in: tx)
        }
    }

    /// An Armed or Running heat goes back to Staged and a Staged heat's pending result is cleared;
    /// a Done heat gets a new one-off heat with the same cars in the same lanes.
    @discardableResult
    public func rerunHeat(_ id: Int) throws -> RerunOutcome {
        try execute("rerun-heat") { tx in
            let baseline = try CorrectionBaseline.load(heat: id, in: tx)
            guard let source = baseline.lineup else { throw EngineError.heatNotFound(Int64(id)) }
            let plan = try Self.planned {
                try Corrections.rerunHeat(source, sequence: baseline.nextSequence)
            }
            return try Self.perform(plan, from: id, in: tx)
        }
    }

    /// A new one-off heat with only that car, in the lane it raced in.
    @discardableResult
    public func rerunCar(_ entry: EntryID, in id: Int) throws -> Int {
        try execute("rerun-car") { tx in
            let baseline = try CorrectionBaseline.load(heat: id, in: tx)
            guard let source = baseline.lineup else { throw EngineError.heatNotFound(Int64(id)) }
            let planned = try Self.planned {
                try Corrections.rerunCar(entry, in: source, sequence: baseline.nextSequence)
            }
            let record = try Self.entry(entry, in: tx)
            if record.removedAt != nil { throw EngineError.entryRemoved(entry) }
            if record.withdrawnAt != nil { throw EngineError.entryWithdrawn(entry) }
            let new = try Self.insertNextHeat(planned, in: tx)
            try Self.joinRunOffRound(of: id, heat: new, in: tx)
            return new
        }
    }

    /// Before a run it corrects the lineup; after a run each time moves to the car that was really
    /// in that lane. With `scheduleMakeUps` the counting heats for cars left short of a lane are
    /// made in the same transaction.
    @discardableResult
    public func swapLanes(
        heat id: Int, _ a: Int, _ b: Int, scheduleMakeUps: Bool = false
    ) throws -> LaneSwapResult {
        try execute("swap-lanes") { tx in
            let baseline = try CorrectionBaseline.load(heat: id, in: tx)
            guard let source = baseline.lineup else { throw EngineError.heatNotFound(Int64(id)) }
            if source.heat.status == .done {
                return .applied(
                    try Self.swapAfterRun(
                        source, a, b, baseline: baseline, scheduleMakeUps: scheduleMakeUps, in: tx))
            }
            let lanes = try Self.planned { try Corrections.swapBeforeRun(source, a, b) }
            if try !tx.unacceptedRuns(heat: Int64(id)).isEmpty {
                throw EngineError.pendingResultExists(heat: id)
            }
            let laneEdit = try Self.laneEditBaseline(in: tx)
            let allowed: Set<HeatStatus> = [.queued, .staged]
            let check = try Self.checkedLaneEdit(
                heat: id, lanes: lanes, baseline: laneEdit,
                entries: try tx.entryRecords().map(Entry.init(record:)), allowing: allowed)
            if !check.warnings.isEmpty {
                return .needsConfirmation(
                    LaneEditProposal(
                        heatID: id, lanes: lanes, warnings: check.warnings, baseline: laneEdit,
                        allowedStatuses: allowed))
            }
            try Self.applyLanes(lanes, to: id, current: check.current, in: tx)
            return .applied(LaneSwapOutcome(needsMakeUp: [], makeUpHeats: []))
        }
    }

    /// Moves a heat's accepted run, and the car's place in the lineup, to an empty lane. The run
    /// keeps its row and `accepted_at`.
    @discardableResult
    public func moveRun(
        heat id: Int, from: Int, to: Int, scheduleMakeUps: Bool = false
    ) throws -> LaneSwapOutcome {
        try execute("move-run") { tx in
            let baseline = try CorrectionBaseline.load(heat: id, in: tx)
            guard let source = baseline.lineup else { throw EngineError.heatNotFound(Int64(id)) }
            guard from != to else { throw EngineError.correctionRefused(.invalidLanes(from, to)) }
            guard (1...max(baseline.laneCount, source.lanes.count)).contains(to) else {
                throw EngineError.invalidLaneResult(lane: to, .unknownLane)
            }
            let own = baseline.runs.filter { $0.heatID == Int64(id) }
            let moving = own.filter { $0.lane == from && $0.acceptedAt != nil }
            guard let latest = moving.max(by: { $0.attempt < $1.attempt }) else {
                throw EngineError.runNotFound(heat: id, lane: from)
            }
            let car = EntryID(latest.entryID)
            let record = try Self.entry(car, in: tx)
            if record.removedAt != nil { throw EngineError.entryRemoved(car) }
            if record.withdrawnAt != nil { throw EngineError.entryWithdrawn(car) }
            guard !own.contains(where: { $0.lane == to }), source.lanes[to - 1] == nil else {
                throw EngineError.laneOccupied(heat: id, lane: to)
            }
            for var run in moving {
                run.lane = to
                try tx.update(
                    run, changes: [FieldChange(field: "lane", old: String(from), new: String(to))],
                    reason: nil)
            }
            if source.lanes[from - 1] == car {
                var lanes = source.lanes
                lanes[from - 1] = nil
                lanes[to - 1] = car
                try Self.applyLanes(lanes, to: id, current: source.lanes, in: tx)
            }
            guard source.heat.counts, source.heat.stage == .main else {
                return LaneSwapOutcome(needsMakeUp: [], makeUpHeats: [])
            }
            let heats = ScheduleDomain.lineups(
                heats: try tx.heatRecords(), lanes: [], runs: try tx.runRecords(),
                laneCount: baseline.laneCount
            ).map(\.heat)
            let need = Corrections.makeUpNeed(
                for: car, lanes: [from, to], runs: try tx.runRecords().map(Run.init(record:)),
                heats: heats)
            guard let need else { return LaneSwapOutcome(needsMakeUp: [], makeUpHeats: []) }
            let made = scheduleMakeUps ? try Self.scheduleMakeUps(for: record, in: tx) : []
            return LaneSwapOutcome(needsMakeUp: [need], makeUpHeats: made)
        }
    }

    nonisolated static func perform(_ plan: RerunPlan, from source: Int, in tx: AuditTransaction)
        throws -> RerunOutcome
    {
        switch plan {
        case .abort(let id):
            try clearAndStage(.abort(heat: id), heat: id, in: tx)
            return .aborted
        case .discardPending(let id):
            try clearAndStage(.discardPending(heat: id), heat: id, in: tx)
            return .discardedPending
        case .oneOff(let planned):
            let id = try insertNextHeat(planned, in: tx)
            try joinRunOffRound(of: source, heat: id, in: tx)
            return .newHeat(id)
        }
    }

    nonisolated static func insertNextHeat(_ planned: PlannedHeat, in tx: AuditTransaction) throws
        -> Int
    {
        let present = Set(
            try tx.entryRecords().filter { $0.withdrawnAt == nil && $0.removedAt == nil }.map {
                EntryID($0.id!)
            })
        guard planned.lanes.contains(where: { $0.map(present.contains) == true }) else {
            throw EngineError.emptyHeat
        }
        let sequence = try makeRoomForNextHeat(in: tx)
        return Int(try insert(planned, sequence: sequence, scheduleID: nil, in: tx))
    }

    nonisolated static func planned<Plan>(_ plan: () throws -> Plan) throws -> Plan {
        do {
            return try plan()
        } catch let error as CorrectionError {
            throw EngineError.correctionRefused(error)
        }
    }

    private nonisolated static func clearAndStage(
        _ input: HeatInput, heat id: Int, in tx: AuditTransaction
    ) throws {
        let step = try HeatTransition.reduce(input, heat: id, in: tx)
        try discardPendingRuns(heat: Int64(id), in: tx)
        try step.commitStatuses(in: tx)
    }

    private nonisolated static func swapAfterRun(
        _ source: HeatLineup, _ a: Int, _ b: Int, baseline: CorrectionBaseline,
        scheduleMakeUps: Bool, in tx: AuditTransaction
    ) throws -> LaneSwapOutcome {
        let plan = try planned {
            try Corrections.swapAfterRun(
                source, a, b, runs: baseline.runs.map(Run.init(record:)),
                heats: ScheduleDomain.lineups(
                    heats: baseline.heats, lanes: baseline.lanes, runs: baseline.runs,
                    laneCount: baseline.laneCount
                ).map(\.heat))
        }
        try applyLanes(plan.lanes, to: source.heat.id, current: source.lanes, in: tx)
        for move in plan.reassignments {
            guard
                var run = baseline.runs.first(where: {
                    $0.heatID == Int64(move.heatID) && $0.attempt == move.attempt
                        && $0.lane == move.lane && $0.entryID == move.from.rawValue
                })
            else { continue }
            run.entryID = move.to.rawValue
            try tx.update(
                run,
                changes: [
                    FieldChange(
                        field: "entry_id", old: String(move.from.rawValue),
                        new: String(move.to.rawValue))
                ], reason: nil)
        }
        var made: [Int] = []
        if scheduleMakeUps {
            for need in plan.needsMakeUp {
                guard let record = try tx.entryRecord(id: need.entry.rawValue) else { continue }
                made += try Self.scheduleMakeUps(for: record, in: tx)
            }
        }
        return LaneSwapOutcome(needsMakeUp: plan.needsMakeUp, makeUpHeats: made)
    }
}

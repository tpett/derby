import DerbyCore
import DerbyStore

public struct SchedulePreview: Sendable, Equatable {
    public var totalHeats: Int
    public var excluded: [ExcludedEntry]
    public var overridden: [EntryID]
}

public struct ScheduleBuild: Sendable, Equatable {
    public var seed: UInt64
    public var totalHeats: Int
    public var excluded: [ExcludedEntry]
    public var overridden: [EntryID]
}

public enum LevelMove: Sendable, Equatable {
    case up, down
}

extension RaceEngine {
    public func previewSchedule() throws -> SchedulePreview {
        let summary: PlanSummary
        do {
            summary = try HeatPlan.summarize(
                entries: snapshot.roster, levels: snapshot.levels, settings: snapshot.settings)
        } catch PlanError.unsupportedLaneCount {
            throw EngineError.invalidSetting(.laneCount)
        }
        return SchedulePreview(
            totalHeats: summary.totalHeats, excluded: summary.excluded,
            overridden: summary.overridden)
    }

    @discardableResult
    public func buildSchedule(seed: UInt64? = nil) throws -> ScheduleBuild {
        let seed = seed ?? UInt64.random(in: .min ... .max)
        return try execute("build-schedule") { tx in
            if try tx.hasAcceptedRun() { throw EngineError.scheduleLocked }
            let existing = try tx.heatRecords()
            if let active = existing.first(where: { $0.status.isActive }) {
                throw EngineError.heatInProgress(heatID: Int(active.id!))
            }
            let settings = try tx.settingsRecord().settings
            let plan = try Self.plan(
                entries: try tx.entryRecords().map(Entry.init(record:)),
                levels: try tx.levelRecords().map(Level.init(record:)), settings: settings,
                seed: seed)
            guard !plan.heats.isEmpty else { throw EngineError.noSchedulableCars }

            let kept = existing.filter { $0.stage != .main }
            try Self.deleteHeats(existing.filter { $0.stage == .main }, in: tx)
            let referenced = Set(kept.compactMap(\.scheduleID))
            for old in try tx.scheduleRecords() where !referenced.contains(old.id!) {
                try tx.delete(old, reason: nil)
            }

            var schedule = ScheduleRecord(
                seed: seed, offsets: plan.groups.flatMap(\.schedule.offsets),
                grouping: settings.grouping, createdAt: tx.at)
            let scheduleID = try tx.insert(&schedule)
            let base = kept.map(\.sequence).max() ?? 0
            for planned in plan.heats {
                try Self.insert(
                    planned, sequence: base + planned.sequence, scheduleID: scheduleID, in: tx)
            }
            return ScheduleBuild(
                seed: seed, totalHeats: plan.heats.count, excluded: plan.excluded,
                overridden: plan.overridden)
        }
    }

    /// Queued scheduled heats follow their level; heats already raced keep their place.
    public func moveLevel(_ id: LevelID, _ move: LevelMove) throws {
        try execute("move-level") { tx in
            let levels = try tx.levelRecords()
            guard let level = levels.first(where: { $0.id == id.rawValue }) else {
                throw EngineError.levelNotFound(id)
            }
            guard level.enabled else { throw EngineError.levelDisabled(id) }
            let racing = levels.filter(\.enabled)
            let index = racing.firstIndex { $0.id == level.id }!
            let neighbour = move == .up ? index - 1 : index + 1
            guard racing.indices.contains(neighbour) else { return }

            var order = levels
            let a = order.firstIndex { $0.id == level.id }!
            let b = order.firstIndex { $0.id == racing[neighbour].id }!
            order.swapAt(a, b)
            try Self.apply(order: order, in: tx)
        }
    }

    /// Lands the level next to the nearest enabled level that has scheduled heats, in one transaction.
    public func moveLevel(_ id: LevelID, direction move: LevelMove) throws {
        try execute("move-level") { tx in
            let levels = try tx.levelRecords()
            guard let level = levels.first(where: { $0.id == id.rawValue }) else {
                throw EngineError.levelNotFound(id)
            }
            guard level.enabled else { throw EngineError.levelDisabled(id) }
            let withHeats = Set(
                try tx.heatRecords().filter { $0.stage == .main }.map(\.groupKey))
            let racing = levels.filter(\.enabled)
            let index = racing.firstIndex { $0.id == level.id }!
            let candidates = Array(
                move == .up ? racing[..<index].reversed() : Array(racing[(index + 1)...]))
            guard let target = candidates.first(where: { withHeats.contains("level-\($0.id!)") })
            else { return }

            var order = levels.filter { $0.id != level.id }
            let at = order.firstIndex { $0.id == target.id }!
            order.insert(level, at: move == .up ? at : at + 1)
            try Self.apply(order: order, in: tx)
        }
    }

    private nonisolated static func apply(order: [LevelRecord], in tx: AuditTransaction) throws {
        for (position, record) in order.enumerated() where record.sortOrder != position {
            var moved = record
            moved.sortOrder = position
            try tx.update(
                moved,
                changes: [
                    FieldChange(
                        field: "sort_order", old: String(record.sortOrder), new: String(position))
                ], reason: nil)
        }

        let rank = Dictionary(
            uniqueKeysWithValues: order.enumerated().map { ("level-\($0.element.id!)", $0.offset) })
        let queued = try tx.heatRecords().filter {
            $0.stage == .main && $0.kind == .scheduled && $0.status == .queued
                && $0.groupKey.hasPrefix("level-")
        }
        let slots = queued.map(\.sequence).sorted()
        let reordered = queued.sorted {
            (rank[$0.groupKey] ?? Int.max, $0.sequence, $0.id!)
                < (rank[$1.groupKey] ?? Int.max, $1.sequence, $1.id!)
        }
        for (heat, slot) in zip(reordered, slots) where heat.sequence != slot {
            try Self.resequence(heat, to: slot, in: tx)
        }
    }

    @discardableResult
    public func addOneOffHeat(lanes: [EntryID?], counts: Bool = false) throws -> Int {
        try execute("add-one-off-heat") { tx in
            let settings = try tx.settingsRecord().settings
            let entries = try tx.entryRecords().map(Entry.init(record:))
            try Self.validate(lanes, replacing: [], laneCount: settings.laneCount, entries: entries)
            let first = entries.first { $0.id == lanes.compactMap({ $0 }).first }!
            let heats = try tx.heatRecords()
            let sequence =
                heats.filter { $0.status == .queued }.map(\.sequence).min()
                ?? (heats.map(\.sequence).max() ?? 0) + 1
            for heat in heats.reversed() where heat.sequence >= sequence {
                try Self.resequence(heat, to: heat.sequence + 1, in: tx)
            }
            let planned = PlannedHeat(
                groupKey: Corrections.groupKey(for: first, grouping: settings.grouping)
                    ?? "official",
                stage: .main, kind: .oneOff, sequence: sequence, counts: counts, lanes: lanes)
            return Int(try Self.insert(planned, sequence: sequence, scheduleID: nil, in: tx))
        }
    }

    public func skipHeat(_ id: Int) throws { try voidQueuedHeat(id, command: "skip-heat") }

    public func deleteHeat(_ id: Int) throws { try voidQueuedHeat(id, command: "delete-heat") }

    public func previewLaneEdit(heat id: Int, lanes: [EntryID?]) throws -> [LaneEditWarning] {
        let state = try store.loadScheduleState()
        let baseline = LaneEditBaseline(
            heats: state.heats, lanes: state.lanes, runs: try store.loadRunRecords(),
            laneCount: snapshot.settings.laneCount)
        return try Self.checkedLaneEdit(
            heat: id, lanes: lanes, baseline: baseline, entries: snapshot.roster
        ).warnings
    }

    @discardableResult
    public func editLanes(heat id: Int, lanes: [EntryID?]) throws -> LaneEditResult {
        try execute("edit-lanes") { tx in
            let baseline = try Self.laneEditBaseline(in: tx)
            let check = try Self.checkedLaneEdit(
                heat: id, lanes: lanes, baseline: baseline,
                entries: try tx.entryRecords().map(Entry.init(record:)))
            if !check.warnings.isEmpty {
                return .needsConfirmation(
                    LaneEditProposal(
                        heatID: id, lanes: lanes, warnings: check.warnings, baseline: baseline))
            }
            try Self.applyLanes(lanes, to: id, current: check.current, in: tx)
            return .applied
        }
    }

    public func confirm(_ proposal: LaneEditProposal) throws {
        try execute("edit-lanes") { tx in
            let baseline = try Self.laneEditBaseline(in: tx)
            guard baseline == proposal.baseline else { throw EngineError.staleProposal }
            let check = try Self.checkedLaneEdit(
                heat: proposal.heatID, lanes: proposal.lanes, baseline: baseline,
                entries: try tx.entryRecords().map(Entry.init(record:)))
            try Self.applyLanes(proposal.lanes, to: proposal.heatID, current: check.current, in: tx)
        }
    }

    @discardableResult
    public func scheduleMakeUps(for id: EntryID) throws -> [Int] {
        try execute("schedule-make-ups") { tx in
            guard let record = try tx.entryRecord(id: id.rawValue) else {
                throw EngineError.entryNotFound(id)
            }
            if record.removedAt != nil { throw EngineError.entryRemoved(id) }
            let settings = try tx.settingsRecord().settings
            let entry = Entry(record: record)
            let racingLevels = Set(
                try tx.levelRecords().filter(\.enabled).compactMap { $0.id.map(LevelID.init) })
            let placed =
                entry.class == .open
                ? settings.openClassEnabled : entry.levelID.map(racingLevels.contains) == true
            guard placed, entry.isSchedulable(weightLimit: settings.weightLimit),
                let groupKey = Corrections.groupKey(for: entry, grouping: settings.grouping)
            else { throw EngineError.entryNotSchedulable(id) }
            guard !(try tx.scheduleRecords().isEmpty) else { throw EngineError.scheduleNotBuilt }

            let heats = try tx.heatRecords()
            let runs = try tx.runRecords()
            let planned = try Corrections.makeUps(
                for: id, groupKey: groupKey, laneCount: settings.laneCount,
                runs: runs.map(Run.init(record:)),
                lineups: ScheduleDomain.lineups(
                    heats: heats, lanes: try tx.heatLaneRecords(), runs: runs,
                    laneCount: settings.laneCount),
                firstSequence: (heats.map(\.sequence).max() ?? 0) + 1)
            return try planned.map {
                Int(try Self.insert($0, sequence: $0.sequence, scheduleID: nil, in: tx))
            }
        }
    }

    private func voidQueuedHeat(_ id: Int, command: String) throws {
        try execute(command) { tx in
            guard var heat = try tx.heatRecord(id: Int64(id)) else {
                throw EngineError.heatNotFound(Int64(id))
            }
            guard heat.status == .queued else {
                throw EngineError.heatNotQueued(heatID: id, status: heat.status)
            }
            heat.status = .voided
            try tx.update(
                heat, changes: [FieldChange(field: "status", old: "queued", new: "voided")],
                reason: nil)
        }
    }

    private nonisolated static func plan(
        entries: [Entry], levels: [Level], settings: Settings, seed: UInt64
    ) throws -> HeatPlan {
        do {
            return try HeatPlan.build(
                entries: entries, levels: levels, settings: settings, seed: seed)
        } catch PlanError.unsupportedLaneCount {
            throw EngineError.invalidSetting(.laneCount)
        }
    }

    private nonisolated static func deleteHeats(_ heats: [HeatRecord], in tx: AuditTransaction)
        throws
    {
        let ids = Set(heats.compactMap(\.id))
        for run in try tx.runRecords() where ids.contains(run.heatID) {
            try tx.delete(run, reason: nil)
        }
        for lane in try tx.heatLaneRecords() where ids.contains(lane.heatID) {
            try tx.deleteLane(lane)
        }
        for heat in heats { try tx.delete(heat, reason: nil) }
    }

    @discardableResult
    private nonisolated static func insert(
        _ planned: PlannedHeat, sequence: Int, scheduleID: Int64?, in tx: AuditTransaction
    ) throws -> Int64 {
        var heat = HeatRecord(
            stage: planned.stage, groupKey: planned.groupKey, sequence: sequence,
            kind: planned.kind, counts: planned.counts, status: .queued, scheduleID: scheduleID)
        let heatID = try tx.insert(&heat)
        for (index, entry) in planned.lanes.enumerated() {
            guard let entry else { continue }
            try tx.insertLane(
                HeatLaneRecord(heatID: heatID, lane: index + 1, entryID: entry.rawValue))
        }
        return heatID
    }

    private nonisolated static func resequence(
        _ heat: HeatRecord, to sequence: Int, in tx: AuditTransaction
    ) throws {
        var moved = heat
        moved.sequence = sequence
        try tx.update(
            moved,
            changes: [
                FieldChange(field: "sequence", old: String(heat.sequence), new: String(sequence))
            ], reason: nil)
    }

    /// Cars that were already in the heat are not checked again: a withdrawn car keeps its lane.
    private nonisolated static func validate(
        _ lanes: [EntryID?], replacing current: [EntryID?], laneCount: Int, entries: [Entry]
    ) throws {
        guard lanes.count == laneCount else {
            throw EngineError.wrongLaneCount(expected: laneCount, got: lanes.count)
        }
        let cars = lanes.compactMap { $0 }
        guard !cars.isEmpty else { throw EngineError.emptyHeat }
        var seen = Set<EntryID>()
        for car in cars where !seen.insert(car).inserted { throw EngineError.duplicateCarInHeat(car) }
        let already = Set(current.compactMap { $0 })
        for car in cars where !already.contains(car) {
            guard let entry = entries.first(where: { $0.id == car }) else {
                throw EngineError.entryNotFound(car)
            }
            if entry.isRemoved { throw EngineError.entryRemoved(car) }
            if entry.isWithdrawn { throw EngineError.entryWithdrawn(car) }
        }
    }

    private nonisolated static func laneEditBaseline(in tx: AuditTransaction) throws
        -> LaneEditBaseline
    {
        LaneEditBaseline(
            heats: try tx.heatRecords(), lanes: try tx.heatLaneRecords(),
            runs: try tx.runRecords(), laneCount: try tx.settingsRecord().settings.laneCount)
    }

    private nonisolated static func applyLanes(
        _ lanes: [EntryID?], to heatID: Int, current: [EntryID?], in tx: AuditTransaction
    ) throws {
        let changed = lanes.indices.filter { current[$0] != lanes[$0] }
        for index in changed {
            if let old = current[index] {
                try tx.deleteLane(
                    HeatLaneRecord(heatID: Int64(heatID), lane: index + 1, entryID: old.rawValue))
            }
        }
        for index in changed {
            if let new = lanes[index] {
                try tx.insertLane(
                    HeatLaneRecord(heatID: Int64(heatID), lane: index + 1, entryID: new.rawValue))
            }
        }
    }

    private nonisolated static func checkedLaneEdit(
        heat id: Int, lanes: [EntryID?], baseline: LaneEditBaseline, entries: [Entry]
    ) throws -> (current: [EntryID?], warnings: [LaneEditWarning]) {
        guard let record = baseline.heats.first(where: { $0.id == Int64(id) }) else {
            throw EngineError.heatNotFound(Int64(id))
        }
        guard record.status == .queued else {
            throw EngineError.heatNotQueued(heatID: id, status: record.status)
        }
        let lineups = ScheduleDomain.lineups(
            heats: baseline.heats, lanes: baseline.lanes, runs: baseline.runs,
            laneCount: baseline.laneCount)
        let source = lineups.first { $0.heat.id == id }!
        var current = source.lanes
        current.append(
            contentsOf: [EntryID?](repeating: nil, count: max(0, lanes.count - current.count)))
        try validate(lanes, replacing: source.lanes, laneCount: baseline.laneCount, entries: entries)
        return (
            current,
            LaneEdit.warnings(
                editing: source, to: lanes, lineups: lineups,
                runs: baseline.runs.map(Run.init(record:)))
        )
    }
}

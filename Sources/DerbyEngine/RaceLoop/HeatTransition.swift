import DerbyCore
import DerbyStore

struct HeatTransition {
    let target: HeatRecord
    let records: [HeatRecord]
    let before: HeatBoard
    let after: HeatBoard

    static func reduce(
        _ input: HeatInput, heat id: Int, in tx: AuditTransaction
    ) throws -> HeatTransition {
        guard let target = try tx.heatRecord(id: Int64(id)) else {
            throw EngineError.heatNotFound(Int64(id))
        }
        var records = try tx.activeHeatRecords()
        if !records.contains(where: { $0.id == target.id }) { records.append(target) }
        let before = HeatBoard(heats: try records.map { try RaceEngine.heat($0, in: tx) })
        let (after, warnings) = HeatMachine.reduce(before, input)
        if let warning = warnings.first { throw EngineError.heatRefused(warning) }
        return HeatTransition(target: target, records: records, before: before, after: after)
    }

    func commitStatuses(in tx: AuditTransaction) throws {
        for (record, (old, new)) in zip(records, zip(before.heats, after.heats)) where old.status != new.status {
            var updated = record
            updated.status = new.status
            try tx.update(
                updated,
                changes: [
                    FieldChange(field: "status", old: old.status.rawValue, new: new.status.rawValue)
                ],
                reason: nil)
        }
    }
}

extension RaceEngine {
    nonisolated static func deleteUnacceptedRuns(heat id: Int64, in tx: AuditTransaction) throws {
        for run in try tx.unacceptedRuns(heat: id) { try deleteRun(run, in: tx) }
    }

    /// Abort and discard keep the jumped rails of the dropped result in the car's count.
    nonisolated static func discardPendingRuns(heat id: Int64, in tx: AuditTransaction) throws {
        let runs = try tx.unacceptedRuns(heat: id)
        for run in runs { try deleteRun(run, in: tx) }
        let jumps = Dictionary(grouping: runs.filter { $0.outcome == .jumpedRail }, by: \.entryID)
        for entryID in jumps.keys.sorted() {
            let old = try entry(EntryID(entryID), in: tx)
            var new = old
            new.discardedJumpedRails += jumps[entryID]!.count
            try tx.update(
                new,
                changes: [
                    FieldChange(
                        field: "discarded_jumped_rails", old: String(old.discardedJumpedRails),
                        new: String(new.discardedJumpedRails))
                ], reason: nil)
        }
    }

    /// The audit row of a delete holds no field values, so the reason carries the whole run.
    nonisolated static func deleteRun(
        _ run: RunRecord, note: String? = nil, in tx: AuditTransaction
    ) throws {
        let time = run.timeUs.map(String.init) ?? "none"
        var reason =
            "heat=\(run.heatID) entry=\(run.entryID) attempt=\(run.attempt) lane=\(run.lane)"
            + " outcome=\(run.outcome.rawValue) time_us=\(time) source=\(run.source.rawValue)"
        if let note { reason += " note=\(note)" }
        try tx.delete(run, reason: reason)
    }
}

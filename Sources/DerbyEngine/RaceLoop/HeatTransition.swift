import DerbyCore
import DerbyStore

/// One heat-machine step applied to the stored heats inside a command's transaction.
struct HeatTransition {
    let target: HeatRecord
    let records: [HeatRecord]
    let before: HeatBoard
    let after: HeatBoard

    /// The heats the machine looks at: the target and every Staged, Armed or Running heat.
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

    /// Writes the status of every heat the step changed.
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
        for run in try tx.unacceptedRuns(heat: id) {
            let result = run.timeUs.map { "\($0)us" } ?? "no time"
            try tx.delete(
                run, reason: "lane \(run.lane) \(run.outcome.rawValue) \(result) (\(run.source.rawValue))")
        }
    }
}

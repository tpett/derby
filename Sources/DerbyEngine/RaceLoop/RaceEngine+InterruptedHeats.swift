import DerbyCore
import DerbyStore

extension RaceEngine {
    /// The timer is no longer armed after a quit or crash, so Armed and Running heats are Staged
    /// again. Pending results stay.
    nonisolated static func restoreInterruptedHeats(in store: EventStore, at now: Timestamp) throws {
        guard try store.heatInPlay() != nil else { return }
        try store.perform("restore-interrupted-heat", at: now) { tx in
            let records = try tx.activeHeatRecords()
            let before = HeatBoard(heats: try records.map { try heat($0, in: tx) })
            let (after, _) = HeatMachine.reduce(before, .crashRestore)
            try HeatTransition(target: records[0], records: records, before: before, after: after)
                .commitStatuses(in: tx)
        }
    }
}

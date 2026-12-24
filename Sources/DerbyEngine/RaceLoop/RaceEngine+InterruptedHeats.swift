import DerbyCore
import DerbyStore

/// A heat that was Armed or Running when the app quit, now Staged again.
public struct InterruptedHeatRecovery: Equatable, Sendable {
    public let heatID: Int64
    public let hadPendingResult: Bool

    public init(heatID: Int64, hadPendingResult: Bool) {
        self.heatID = heatID
        self.hadPendingResult = hadPendingResult
    }
}

extension RaceEngine {
    /// The timer is no longer armed after a quit or crash, so Armed and Running heats are Staged
    /// again. Pending results stay.
    nonisolated static func restoreInterruptedHeats(
        in store: EventStore, at now: Timestamp
    ) throws -> InterruptedHeatRecovery? {
        guard let inPlay = try store.heatInPlay(), let heatID = inPlay.id else { return nil }
        let recovery = InterruptedHeatRecovery(
            heatID: heatID, hadPendingResult: try store.hasUnacceptedRuns(heat: heatID))
        try store.perform("restore-interrupted-heat", at: now) { tx in
            let records = try tx.activeHeatRecords()
            let before = HeatBoard(heats: try records.map { try heat($0, in: tx) })
            let (after, _) = HeatMachine.reduce(before, .crashRestore)
            try HeatTransition(target: records[0], records: records, before: before, after: after)
                .commitStatuses(in: tx)
        }
        return recovery
    }

    public func acknowledgeInterruptedHeatRecovery() {
        interruptedHeatRecovery = nil
    }
}

import DerbyCore
import DerbyStore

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
    /// again. Pending results stay. The notice is stored with the event until acknowledged.
    nonisolated static func restoreInterruptedHeats(
        in store: EventStore, at now: Timestamp
    ) throws -> InterruptedHeatRecovery? {
        if let inPlay = try store.heatInPlay(), let heatID = inPlay.id {
            let notice = InterruptedHeatNoticeRecord(
                heatID: heatID, hadPendingResult: try store.hasUnacceptedRuns(heat: heatID))
            try store.perform("restore-interrupted-heat", at: now) { tx in
                let records = try tx.activeHeatRecords()
                let before = HeatBoard(heats: try records.map { try heat($0, in: tx) })
                let (after, _) = HeatMachine.reduce(before, .crashRestore)
                try HeatTransition(target: records[0], records: records, before: before, after: after)
                    .commitStatuses(in: tx)
                try tx.replaceInterruptedHeatNotice(with: notice)
            }
        }
        return try store.interruptedHeatNotice().map {
            InterruptedHeatRecovery(heatID: $0.heatID, hadPendingResult: $0.hadPendingResult)
        }
    }

    public func acknowledgeInterruptedHeatRecovery() throws {
        try execute("acknowledge-interrupted-heat") { try $0.clearInterruptedHeatNotice() }
        interruptedHeatRecovery = nil
    }
}

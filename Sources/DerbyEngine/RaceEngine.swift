import DerbyCore
import DerbyStore
import Foundation
import Observation

@MainActor @Observable
public final class RaceEngine {
    public nonisolated static let defaultTitle = "Worthy Derby"

    public let store: EventStore
    /// Hand this value, not the engine, to the public window.
    public private(set) var snapshot: EngineSnapshot

    public internal(set) var timerState = TimerState()
    public internal(set) var displayEvent: DisplayEventNotice?
    /// Set when the latest backup, from any trigger, failed; cleared by the next success.
    public internal(set) var backupFailure: String?
    public internal(set) var lastBackup: Timestamp?
    /// Set when this open found an Armed or Running heat and staged it again.
    public internal(set) var interruptedHeatRecovery: InterruptedHeatRecovery?
    public internal(set) var isBackingUp = false
    var backupRefused: BackupDestination?

    @ObservationIgnored var timerSession: TimerSession?
    @ObservationIgnored var backupAction: (@Sendable (Timestamp) async throws -> Void)?
    @ObservationIgnored var outstandingBackups: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored var backupSchedule = BackupSchedule.standard
    @ObservationIgnored var managedBackups: ManagedBackups?
    @ObservationIgnored var backupGeneration = 0
    @ObservationIgnored var appliedBackupGeneration = 0
    @ObservationIgnored let clock: @Sendable () -> Timestamp
    @ObservationIgnored var logoFiles = LogoFileOperations.live
    @ObservationIgnored var photoHooks = PhotoHooks.live

    public init(
        store: EventStore,
        clock: @escaping @Sendable () -> Timestamp = RaceEngine.systemClock
    ) throws {
        let recovery = try Self.restoreInterruptedHeats(in: store, at: clock())
        self.store = store
        self.clock = clock
        self.snapshot = try EngineSnapshot.load(from: store)
        self.interruptedHeatRecovery = recovery
    }

    public nonisolated static func systemClock() -> Timestamp {
        Timestamp(Date())!
    }

    public func reload() throws {
        let loaded = try EngineSnapshot.load(from: store)
        if loaded != snapshot { snapshot = loaded }
        if let offered = timerState.noResultHeat,
            loaded.schedule.heats.first(where: { Int64($0.id) == offered })?.status != .running
        {
            timerState.noResultHeat = nil
        }
    }

    @discardableResult
    func execute<Result: Sendable>(
        _ command: String, _ body: @Sendable (AuditTransaction) throws -> Result
    ) throws -> Result {
        let result = try store.perform(command, at: clock(), body)
        try reload()
        return result
    }
}

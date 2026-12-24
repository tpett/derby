import DerbyCore
import DerbyStore
import Foundation

extension RaceEngine {
    public func backUpOnAcceptance(_ coordinator: BackupCoordinator) {
        backupAction = { now in _ = try await coordinator.trigger(.acceptedHeat, now: now) }
    }

    func triggerBackup(_ trigger: BackupTrigger = .acceptedHeat) {
        let now = clock()
        let action: @Sendable (Timestamp) async throws -> Void
        var target: BackupDestination?
        if let managed = managedBackups {
            guard case .ready(let destination) = backupReadiness else { return }
            let coordinator = managed.coordinator(for: destination, store: store, schedule: backupSchedule)
            let eventFolder = store.folder
            target = destination
            action = { now in
                if Self.canonicallyContains(destination.folder, inside: eventFolder) {
                    throw EngineError.backupInsideEvent
                }
                _ = try await coordinator.trigger(.manual, now: now)
            }
        } else if let fixed = backupAction {
            action = fixed
        } else {
            return
        }
        guard backupSchedule.isDue(trigger, lastBackup: lastBackup, now: now) else { return }
        if trigger == .interval, !outstandingBackups.isEmpty { return }
        backupGeneration += 1
        let generation = backupGeneration
        isBackingUp = true
        let backup = Task.detached { try await action(now) }
        outstandingBackups[generation] = Task { @MainActor [weak self] in
            let outcome = await backup.result
            guard let self else { return }
            outstandingBackups[generation] = nil
            isBackingUp = !outstandingBackups.isEmpty
            guard generation > appliedBackupGeneration else { return }
            appliedBackupGeneration = generation
            switch outcome {
            case .success:
                backupFailure = nil
                backupRefused = nil
                lastBackup = now
                managedBackups?.rearm(every: backupSchedule.interval)
            case .failure(let error):
                if let target, error as? EngineError == .backupInsideEvent {
                    backupRefused = target
                } else {
                    backupFailure = Self.backupFailureText(error)
                }
            }
        }
    }

    /// Waits for every backup that has started.
    public func waitForBackups() async {
        while let task = outstandingBackups.values.first { await task.value }
    }
}

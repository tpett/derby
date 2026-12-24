import DerbyCore
import DerbyStore
import Foundation

extension RaceEngine {
    /// Backs the event up after every accepted heat, off the main actor.
    public func backUpOnAcceptance(_ coordinator: BackupCoordinator) {
        backupAction = { now in _ = try await coordinator.trigger(.acceptedHeat, now: now) }
    }

    func triggerBackup() {
        guard let action = backupAction else { return }
        let now = clock()
        backupGeneration += 1
        let generation = backupGeneration
        let backup = Task.detached { try await action(now) }
        outstandingBackups[generation] = Task { @MainActor [weak self] in
            let outcome = await backup.result
            guard let self else { return }
            outstandingBackups[generation] = nil
            guard generation > appliedBackupGeneration else { return }
            appliedBackupGeneration = generation
            switch outcome {
            case .success: backupFailure = nil
            case .failure(let error): backupFailure = String(describing: error)
            }
        }
    }

    func waitForBackups() async {
        while let task = outstandingBackups.values.first { await task.value }
    }
}

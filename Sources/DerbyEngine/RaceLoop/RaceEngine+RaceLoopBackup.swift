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
        let backup = Task.detached { try await action(now) }
        backupTasks.append(
            Task { @MainActor [weak self] in
                let outcome = await backup.result
                switch outcome {
                case .success: self?.backupFailure = nil
                case .failure(let error): self?.backupFailure = String(describing: error)
                }
            })
    }

    func waitForBackups() async {
        let pending = backupTasks
        for task in pending { await task.value }
        backupTasks.removeAll { task in pending.contains { $0 == task } }
    }
}

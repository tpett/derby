import DerbyCore
import DerbyStore
import Foundation

public enum BackupReadiness: Equatable, Sendable {
    case notConfigured
    case unusable(EngineError)
    case ready(BackupDestination)
}

public struct BackupStatus: Equatable, Sendable {
    public var readiness: BackupReadiness
    public var lastSuccess: Timestamp?
    /// From the latest backup; cleared by the next success.
    public var failure: String?
    public var isRunning: Bool
}

@MainActor
final class ManagedBackups {
    let ticker: any BackupTicker
    let makeCoordinator: (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering
    var coordinators: [BackupDestination: any BackupTriggering] = [:]

    init(
        ticker: any BackupTicker,
        makeCoordinator: @escaping (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering
    ) {
        self.ticker = ticker
        self.makeCoordinator = makeCoordinator
    }

    func coordinator(
        for destination: BackupDestination, store: EventStore, schedule: BackupSchedule
    ) -> any BackupTriggering {
        if let existing = coordinators[destination] { return existing }
        let made = makeCoordinator(store, destination, schedule)
        coordinators[destination] = made
        return made
    }
}

extension RaceEngine {
    public var backupStatus: BackupStatus {
        BackupStatus(
            readiness: backupReadiness, lastSuccess: lastBackup, failure: backupFailure,
            isRunning: isBackingUp)
    }

    /// Backs up after each accepted heat and on every tick of `ticker`, to the folder currently in
    /// Event Settings. Replaces any earlier call; `stopBackups` ends it.
    public func startBackups(
        ticker: any BackupTicker, schedule: BackupSchedule = .standard,
        makeCoordinator: @escaping (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering = {
            BackupCoordinator(store: $0, destination: $1, schedule: $2)
        }
    ) {
        managedBackups?.ticker.stop()
        backupSchedule = schedule
        managedBackups = ManagedBackups(ticker: ticker, makeCoordinator: makeCoordinator)
        ticker.start(every: schedule.interval) { [weak self] in self?.triggerBackup(.interval) }
    }

    /// Stops the timer and any new backup, then waits for the one in flight, so the store can close.
    public func stopBackups() async {
        managedBackups?.ticker.stop()
        managedBackups = nil
        backupAction = nil
        await waitForBackups()
    }

    /// Ignores the cadence. Throws when there is nowhere usable to put the backup.
    public func backUpNow() throws {
        switch backupReadiness {
        case .notConfigured: throw EngineError.backupNotConfigured
        case .unusable(let error): throw error
        case .ready: triggerBackup(.manual)
        }
    }

    var backupReadiness: BackupReadiness {
        guard
            let text = snapshot.settings.backupFolder?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { return .notConfigured }
        guard let destination = try? BackupDestination(path: text) else {
            return .unusable(.invalidSetting(.backupFolder))
        }
        if Self.contains(destination.folder, inside: store.folder) {
            return .unusable(.backupInsideEvent)
        }
        return .ready(destination)
    }

    private static func contains(_ url: URL, inside folder: URL) -> Bool {
        let inner = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let outer = folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return inner.starts(with: outer)
    }

    static func backupFailureText(_ error: any Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

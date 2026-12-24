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

    public init(
        readiness: BackupReadiness, lastSuccess: Timestamp? = nil, failure: String? = nil,
        isRunning: Bool = false
    ) {
        self.readiness = readiness
        self.lastSuccess = lastSuccess
        self.failure = failure
        self.isRunning = isRunning
    }
}

@MainActor
final class ManagedBackups {
    let ticker: any BackupTicker
    let makeCoordinator: (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering
    var coordinators: [BackupDestination: any BackupTriggering] = [:]
    var tick: (@MainActor () -> Void)?

    func rearm(every microseconds: Int64) {
        if let tick { ticker.start(every: microseconds, tick) }
    }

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
        makeCoordinator: @escaping (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering =
            RaceEngine.liveBackupCoordinator
    ) {
        managedBackups?.ticker.stop()
        backupSchedule = schedule
        let managed = ManagedBackups(ticker: ticker, makeCoordinator: makeCoordinator)
        managed.tick = { [weak self] in self?.triggerBackup(.interval) }
        managedBackups = managed
        managed.rearm(every: schedule.interval)
    }

    public nonisolated static func liveBackupCoordinator(
        store: EventStore, destination: BackupDestination, schedule: BackupSchedule
    ) -> any BackupTriggering {
        BackupCoordinator(store: store, destination: destination, schedule: schedule)
    }

    /// Stops the timer and any new backup. A backup already running continues: await
    /// `waitForBackups` before closing the store.
    public func stopBackups() {
        managedBackups?.ticker.stop()
        managedBackups = nil
        backupAction = nil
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
        if backupRefused == destination
            || Self.lexicallyContains(destination.folder, inside: store.folder)
        {
            return .unusable(.backupInsideEvent)
        }
        return .ready(destination)
    }

    private static func lexicallyContains(_ url: URL, inside folder: URL) -> Bool {
        url.standardizedFileURL.pathComponents.starts(with: folder.standardizedFileURL.pathComponents)
    }

    nonisolated static func canonicallyContains(_ url: URL, inside folder: URL) -> Bool {
        let inner = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return inner.starts(with: folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents)
    }

    static func backupFailureText(_ error: any Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

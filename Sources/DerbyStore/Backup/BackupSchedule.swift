public enum BackupTrigger: Hashable, Sendable {
    case acceptedHeat
    case interval
    case manual
}

public protocol BackupTriggering: Sendable {
    /// Nil when the trigger is not due yet.
    func trigger(_ trigger: BackupTrigger, now: Timestamp) async throws -> BackupReport?
}

public struct BackupSchedule: Hashable, Sendable {
    public var interval: Int64

    public static let standard = BackupSchedule(interval: 5 * 60 * 1_000_000)

    public init(interval: Int64) {
        self.interval = interval
    }

    public func isDue(_ trigger: BackupTrigger, lastBackup: Timestamp?, now: Timestamp) -> Bool {
        switch trigger {
        case .acceptedHeat, .manual:
            return true
        case .interval:
            guard let last = lastBackup else { return true }
            let (elapsed, overflow) = now.microsecondsSinceEpoch.subtractingReportingOverflow(
                last.microsecondsSinceEpoch)
            if overflow { return now > last }
            return elapsed >= interval
        }
    }
}

/// Runs backups for one event when a trigger fires; the caller supplies the clock and the timer.
public actor BackupCoordinator: BackupTriggering {
    private let store: EventStore
    private let destination: BackupDestination
    private let schedule: BackupSchedule
    private let retention: RetentionPolicy
    private var lastBackup: Timestamp?

    public init(
        store: EventStore, destination: BackupDestination, schedule: BackupSchedule = .standard,
        retention: RetentionPolicy = .standard
    ) {
        self.store = store
        self.destination = destination
        self.schedule = schedule
        self.retention = retention
    }

    public func trigger(_ trigger: BackupTrigger, now: Timestamp) throws -> BackupReport? {
        guard schedule.isDue(trigger, lastBackup: lastBackup, now: now) else { return nil }
        let report = try store.backup(to: destination, at: now, retention: retention)
        lastBackup = now
        return report
    }
}

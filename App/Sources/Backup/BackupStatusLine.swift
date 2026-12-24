import DerbyEngine
import DerbyStore
import Foundation

struct BackupStatusLine: Equatable {
    enum Tone: Equatable { case good, neutral, problem }

    var text: String
    var tone: Tone

    static func make(
        _ status: BackupStatus, timeZone: TimeZone = .current, locale: Locale = .current
    ) -> BackupStatusLine {
        let clock = { (stamp: Timestamp) in
            stamp.date.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
        }
        switch status.readiness {
        case .notConfigured:
            return BackupStatusLine(text: BackupMessages.off, tone: .problem)
        case .unusable(let error):
            return BackupStatusLine(
                text: SettingsMessages.message(for: error, levelName: nil), tone: .problem)
        case .ready:
            break
        }
        if let failure = status.failure {
            let earlier =
                status.lastSuccess.map { "Last good backup \(clock($0))." }
                ?? "No backup has been written yet."
            return BackupStatusLine(text: "Backup failed: \(failure). \(earlier)", tone: .problem)
        }
        if status.isRunning { return BackupStatusLine(text: "Backing up…", tone: .neutral) }
        if let last = status.lastSuccess {
            return BackupStatusLine(text: "Last backup \(clock(last))", tone: .good)
        }
        return BackupStatusLine(
            text: "No backup yet. One is written after each accepted heat.", tone: .neutral)
    }
}

enum BackupMessages {
    static let off = "Backups are off. Choose a backup folder in Event Settings."
    static let noEvent = "Open an event first."

    static func blocker(_ readiness: BackupReadiness) -> String? {
        switch readiness {
        case .notConfigured:
            SettingsMessages.message(for: .backupNotConfigured, levelName: nil)
        case .unusable(let error): SettingsMessages.message(for: error, levelName: nil)
        case .ready: nil
        }
    }
}

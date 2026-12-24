import DerbyStore
import Foundation

struct RestoreMessage: Equatable {
    let summary: String
    let remediation: String
}

enum RestoreMessages {
    static func message(for error: Error) -> RestoreMessage {
        if let backup = error as? BackupError, let known = message(for: backup) { return known }
        if let session = error as? EventSessionError {
            return RestoreMessage(
                summary: session.message,
                remediation: "If the restored copy was created, open it with Open Event….")
        }
        if let eventError = error as? EventStoreError, case .newerSchema = eventError {
            return newerSchema
        }
        if isDiskFull(error) {
            return RestoreMessage(
                summary: "The disk is full, so the event could not be restored.",
                remediation: "Free up space, or choose a location on a different disk, then try again.")
        }
        if isNotWritable(error) {
            return RestoreMessage(
                summary: "That location cannot be written to.",
                remediation: "Choose a different location for the restored event.")
        }
        if isMissing(error) {
            return RestoreMessage(
                summary: "The backup folder or a file in it is missing.",
                remediation: "Reconnect the backup drive, or choose the backup folder again.")
        }
        return RestoreMessage(
            summary: "The backup could not be restored: \(error.localizedDescription)",
            remediation: "Nothing was restored. Try another backup or a different location.")
    }

    private static let newerSchema = RestoreMessage(
        summary: "This backup was made by a newer version of Derby.",
        remediation: "Update Derby to restore it, or restore an older backup.")

    private static func message(for error: BackupError) -> RestoreMessage? {
        switch error {
        case .missingAsset(let path):
            RestoreMessage(
                summary: "The file \(URL(filePath: path).lastPathComponent) is missing from the backup folder.",
                remediation: "Restore an older backup, or put the file back in the backup folder's assets.")
        case .newerSchema: newerSchema
        case .corruptSnapshot:
            RestoreMessage(
                summary: "This backup is damaged and cannot be read.",
                remediation: "Restore another backup; an older one may still be intact.")
        case .restoreTargetExists(let url):
            RestoreMessage(
                summary: "\(url.lastPathComponent) already exists, so nothing was restored.",
                remediation: "Choose a different name or location for the restored event.")
        case .exclusiveRenameUnsupported:
            RestoreMessage(
                summary: "That location cannot safely receive a restored event, so nothing was restored.",
                remediation: "Choose a location on a disk that supports safe renames, such as the Mac's own disk.")
        case .restoreTargetInsideBackup:
            RestoreMessage(
                summary: "The restored event cannot be saved inside the backup folder.",
                remediation: "Choose a location outside the backup folder.")
        case .invalidAssetName, .unsafeDestination:
            RestoreMessage(
                summary: error.errorDescription ?? "The backup is not valid.",
                remediation: "Choose the folder Derby wrote the backups to.")
        default: nil
        }
    }

    private static func isDiskFull(_ error: Error) -> Bool {
        (error as? CocoaError)?.code == .fileWriteOutOfSpace
            || (error as? POSIXError)?.code == .ENOSPC
    }

    private static func isNotWritable(_ error: Error) -> Bool {
        if let code = (error as? CocoaError)?.code {
            return code == .fileWriteNoPermission || code == .fileWriteVolumeReadOnly
        }
        guard let code = (error as? POSIXError)?.code else { return false }
        return [.EACCES, .EPERM, .EROFS].contains(code)
    }

    private static func isMissing(_ error: Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileReadNoSuchFile || code == .fileNoSuchFile
            || (error as? POSIXError)?.code == .ENOENT
    }
}

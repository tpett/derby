import Foundation

public enum SyncedLocation: Hashable, Sendable {
    case iCloudDrive
    case cloudStorage
    case desktop
    case documents
}

public enum BackupWarning: Hashable, Sendable {
    case synced(SyncedLocation)
    case sameDiskAsEvent
}

public struct BackupLocationAssessment: Hashable, Sendable {
    public var synced: SyncedLocation?
    public var sameDiskAsEvent: Bool

    public var warnings: [BackupWarning] {
        (synced.map { [.synced($0)] } ?? []) + (sameDiskAsEvent ? [.sameDiskAsEvent] : [])
    }
}

public enum BackupLocation {
    public static func syncedLocation(of path: URL, home: URL) -> SyncedLocation? {
        let components = path.standardizedFileURL.pathComponents
        let homeComponents = home.standardizedFileURL.pathComponents
        let candidates: [([String], SyncedLocation)] = [
            (["Library", "Mobile Documents"], .iCloudDrive),
            (["Library", "CloudStorage"], .cloudStorage),
            (["Desktop"], .desktop),
            (["Documents"], .documents),
        ]
        for (suffix, location) in candidates {
            let prefix = homeComponents + suffix
            if components.starts(with: prefix) { return location }
        }
        return nil
    }

    public static func assess(destination: URL, eventFolder: URL, home: URL) throws
        -> BackupLocationAssessment
    {
        BackupLocationAssessment(
            synced: syncedLocation(of: destination, home: home),
            sameDiskAsEvent: try volume(of: destination).isEqual(try volume(of: eventFolder)))
    }

    private static func volume(of url: URL) throws -> any NSObjectProtocol {
        var existing = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            existing.deleteLastPathComponent()
        }
        let values = try existing.resourceValues(forKeys: [.volumeIdentifierKey])
        guard let identifier = values.volumeIdentifier else {
            throw CocoaError(.fileReadUnknown)
        }
        return identifier
    }
}

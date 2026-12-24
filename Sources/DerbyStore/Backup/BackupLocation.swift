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
    case destinationOnInternalDisk
}

public struct BackupLocationAssessment: Hashable, Sendable {
    public var synced: SyncedLocation?
    public var sameDiskAsEvent: Bool
    public var destinationOnInternalDisk: Bool

    public var warnings: [BackupWarning] {
        (synced.map { [.synced($0)] } ?? [])
            + (sameDiskAsEvent ? [.sameDiskAsEvent] : [])
            + (destinationOnInternalDisk ? [.destinationOnInternalDisk] : [])
    }
}

public struct VolumeInfo: Hashable, Sendable {
    public var id: String
    public var isInternal: Bool
    public var isRemovable: Bool
    public var isLocal: Bool

    public init(id: String, isInternal: Bool, isRemovable: Bool, isLocal: Bool) {
        self.id = id
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isLocal = isLocal
    }
}

public protocol VolumeInspecting: Sendable {
    /// The volume holding `url`, or the nearest existing ancestor when `url` does not exist yet.
    func volume(containing url: URL) throws -> VolumeInfo
}

public struct SystemVolumeInspector: VolumeInspecting {
    public init() {}

    public func volume(containing url: URL) throws -> VolumeInfo {
        let existing = BackupLocation.nearestExistingAncestor(of: url)
        let values = try existing.resourceValues(forKeys: [
            .volumeUUIDStringKey, .volumeURLKey, .volumeIsInternalKey, .volumeIsRemovableKey,
            .volumeIsLocalKey,
        ])
        guard let id = values.volumeUUIDString ?? values.volume?.path else {
            throw CocoaError(.fileReadUnknown)
        }
        return VolumeInfo(
            id: id, isInternal: values.volumeIsInternal ?? true,
            isRemovable: values.volumeIsRemovable ?? false, isLocal: values.volumeIsLocal ?? true)
    }
}

public enum BackupLocation {
    /// Classifies by the path as written and by its symlink-resolved form, so an alias into a
    /// synced folder is caught.
    public static func syncedLocation(of path: URL, home: URL) -> SyncedLocation? {
        lexicalSyncedLocation(of: path.standardizedFileURL, home: home.standardizedFileURL)
            ?? lexicalSyncedLocation(of: canonical(path), home: canonical(home))
    }

    public static func assess(
        destination: URL, eventFolder: URL, home: URL,
        volumes: some VolumeInspecting = SystemVolumeInspector()
    ) throws -> BackupLocationAssessment {
        for url in [destination, eventFolder, home] {
            guard url.isFileURL, url.path.hasPrefix("/") else {
                throw BackupError.relativePath(url.absoluteString)
            }
        }
        let target = try volumes.volume(containing: destination)
        let event = try volumes.volume(containing: eventFolder)
        return BackupLocationAssessment(
            synced: syncedLocation(of: destination, home: home),
            sameDiskAsEvent: target.id == event.id,
            destinationOnInternalDisk: target.isInternal && !target.isRemovable)
    }

    static func nearestExistingAncestor(of url: URL) -> URL {
        var existing = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            existing.deleteLastPathComponent()
        }
        return existing
    }

    private static func canonical(_ url: URL) -> URL {
        let standard = url.standardizedFileURL
        let existing = nearestExistingAncestor(of: standard)
        let suffix = standard.pathComponents.dropFirst(existing.pathComponents.count)
        return suffix.reduce(existing.resolvingSymlinksInPath()) {
            $0.appendingPathComponent($1)
        }
    }

    private static func lexicalSyncedLocation(of path: URL, home: URL) -> SyncedLocation? {
        let components = path.pathComponents
        let homeComponents = home.pathComponents
        let candidates: [([String], SyncedLocation)] = [
            (["Library", "Mobile Documents"], .iCloudDrive),
            (["Library", "CloudStorage"], .cloudStorage),
            (["Desktop"], .desktop),
            (["Documents"], .documents),
        ]
        return candidates.first { components.starts(with: homeComponents + $0.0) }?.1
    }
}

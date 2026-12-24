import Foundation

public enum BackupError: Error, Equatable {
    case snapshotExists(Timestamp)
    case invalidTimestamp(Timestamp)
    case restoreTargetExists(URL)
}

public struct BackupDestination: Hashable, Sendable {
    public let folder: URL

    public var snapshotsFolder: URL { folder.appendingPathComponent("snapshots", isDirectory: true) }
    public var photosFolder: URL {
        folder.appendingPathComponent("assets", isDirectory: true)
            .appendingPathComponent(EventStore.photosFolderName, isDirectory: true)
    }
    public var brandingFolder: URL {
        folder.appendingPathComponent("assets", isDirectory: true)
            .appendingPathComponent(EventStore.brandingFolderName, isDirectory: true)
    }

    public init(folder: URL) {
        self.folder = folder
    }

    /// Complete snapshots, oldest first. Unfinished and foreign entries are ignored.
    public func snapshots() throws -> [BackupSnapshot] {
        guard FileManager.default.fileExists(atPath: snapshotsFolder.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: snapshotsFolder.path)
        return names.compactMap { name in
            Self.timestamp(fromSnapshotName: name).map {
                BackupSnapshot(
                    timestamp: $0,
                    folder: snapshotsFolder.appendingPathComponent(name, isDirectory: true),
                    destination: self)
            }
        }.sorted { $0.timestamp < $1.timestamp }
    }

    static let snapshotPrefix = "backup-"
    static let snapshotSuffix = ".derby"
    static let partialSuffix = ".partial"

    static func snapshotName(_ timestamp: Timestamp) -> String {
        let digits = String(timestamp.microsecondsSinceEpoch)
        return snapshotPrefix + String(repeating: "0", count: 20 - digits.count) + digits
            + snapshotSuffix
    }

    private static func timestamp(fromSnapshotName name: String) -> Timestamp? {
        guard name.hasPrefix(snapshotPrefix), name.hasSuffix(snapshotSuffix) else { return nil }
        let digits = name.dropFirst(snapshotPrefix.count).dropLast(snapshotSuffix.count)
        guard digits.count == 20, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
            let micros = Int64(digits)
        else { return nil }
        return Timestamp(microsecondsSinceEpoch: micros)
    }
}

public struct BackupSnapshot: Hashable, Sendable {
    public let timestamp: Timestamp
    public let folder: URL
    public let destination: BackupDestination

    /// Rebuilds a full event folder: the snapshot database plus every photo and branding asset
    /// held by the destination, so recovery needs nothing from the source laptop.
    public func restore(to target: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else {
            throw BackupError.restoreTargetExists(target)
        }
        let building = target.appendingPathExtension("restoring")
        try? fm.removeItem(at: building)
        do {
            try fm.createDirectory(at: building, withIntermediateDirectories: true)
            try fm.copyItem(
                at: folder.appendingPathComponent(EventStore.databaseFileName),
                to: building.appendingPathComponent(EventStore.databaseFileName))
            try fm.copyAssets(
                from: destination.photosFolder,
                to: building.appendingPathComponent(EventStore.photosFolderName, isDirectory: true))
            try fm.copyAssets(
                from: destination.brandingFolder,
                to: building.appendingPathComponent(EventStore.brandingFolderName, isDirectory: true))
            try fm.moveItem(at: building, to: target)
        } catch {
            try? fm.removeItem(at: building)
            throw error
        }
    }
}

public struct BackupReport: Hashable, Sendable {
    public let snapshot: BackupSnapshot
    public let pruned: [Timestamp]
}

extension FileManager {
    /// Copies each regular, non-hidden file in `source` that `target` does not already hold.
    /// Files land under a temporary name first so an interrupted copy is never mistaken for a
    /// finished one.
    func copyAssets(from source: URL, to target: URL) throws {
        try createDirectory(at: target, withIntermediateDirectories: true)
        guard fileExists(atPath: source.path) else { return }
        let entries = try contentsOfDirectory(
            at: source, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles])
        for entry in entries {
            guard try entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            let final = target.appendingPathComponent(entry.lastPathComponent)
            guard !fileExists(atPath: final.path) else { continue }
            let temporary = target.appendingPathComponent(".copying-\(UUID().uuidString)")
            do {
                try copyItem(at: entry, to: temporary)
                try moveItem(at: temporary, to: final)
            } catch {
                try? removeItem(at: temporary)
                throw error
            }
        }
    }
}

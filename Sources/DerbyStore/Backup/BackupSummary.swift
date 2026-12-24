import Foundation

public enum BackupSnapshotState: Hashable, Sendable {
    case restorable
    case newerSchema
    case missingAsset(path: String)
    case unreadable
}

public struct BackupSnapshotSummary: Hashable, Sendable {
    public let snapshot: BackupSnapshot
    public let title: String
    /// The database plus every referenced asset file that is present in the destination.
    public let sizeBytes: Int64
    public let state: BackupSnapshotState
}

extension BackupDestination {
    /// Newest first. A snapshot that cannot be restored is still listed, with the reason.
    public func summaries() throws -> [BackupSnapshotSummary] {
        try snapshots().reversed().map { $0.summary() }
    }
}

extension BackupSnapshot {
    var databaseFile: URL { folder.appendingPathComponent(EventStore.databaseFileName) }

    public func summary() -> BackupSnapshotSummary {
        let databaseBytes = Self.size(of: databaseFile)
        guard let contents = try? readContents() else {
            return BackupSnapshotSummary(
                snapshot: self, title: "", sizeBytes: databaseBytes, state: .unreadable)
        }
        guard let references = try? BackupAssets.references(inSnapshotAt: databaseFile) else {
            return BackupSnapshotSummary(
                snapshot: self, title: contents.title, sizeBytes: databaseBytes, state: .unreadable)
        }
        let assets =
            references.photos.map { destination.photosFolder.appendingPathComponent($0) }
            + references.branding.map { destination.brandingFolder.appendingPathComponent($0) }
        let present = assets.filter(BackupDestination.isRegularFile)
        let size = present.reduce(databaseBytes) { $0 + Self.size(of: $1) }
        let state: BackupSnapshotState =
            contents.newerSchema
            ? .newerSchema
            : assets.first { !BackupDestination.isRegularFile($0) }.map { .missingAsset(path: $0.path) }
                ?? .restorable
        return BackupSnapshotSummary(snapshot: self, title: contents.title, sizeBytes: size, state: state)
    }

    func requireRestorableDatabase() throws {
        do {
            try SnapshotDatabase.read(databaseFile) { try $0.requireIntegrity() }
        } catch {
            throw BackupError.corruptSnapshot(timestamp)
        }
        let contents: (title: String, newerSchema: Bool)
        do {
            contents = try readContents()
        } catch {
            throw BackupError.corruptSnapshot(timestamp)
        }
        if contents.newerSchema { throw BackupError.newerSchema(timestamp) }
    }

    private func readContents() throws -> (title: String, newerSchema: Bool) {
        try SnapshotDatabase.read(databaseFile) { database in
            let applied = Set(try database.firstColumn("SELECT identifier FROM grdb_migrations").compactMap { $0 })
            let unknown = applied.subtracting(EventSchema.migrator.migrations)
            let title = try database.firstColumn("SELECT title FROM event LIMIT 1").first ?? nil
            return (title ?? "", !unknown.isEmpty)
        }
    }

    private static func size(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}

import Foundation
import GRDB

extension EventStore {
    /// Snapshots the database with `VACUUM INTO`, copies exactly the photo and branding files that
    /// snapshot references, publishes it, then prunes what retention no longer keeps.
    @discardableResult
    public func backup(
        to destination: BackupDestination, at timestamp: Timestamp,
        retention: RetentionPolicy = .standard
    ) throws -> BackupReport {
        try backup(to: destination, at: timestamp, retention: retention, afterSnapshot: {})
    }

    @discardableResult
    func backup(
        to destination: BackupDestination, at timestamp: Timestamp,
        retention: RetentionPolicy = .standard, afterSnapshot: () throws -> Void
    ) throws -> BackupReport {
        guard timestamp.microsecondsSinceEpoch >= 0 else {
            throw BackupError.invalidTimestamp(timestamp)
        }
        let fm = FileManager.default
        try destination.prepare()
        try destination.removeStaleStagingFolders()

        let final = destination.snapshotsFolder.appendingPathComponent(
            BackupDestination.snapshotName(timestamp), isDirectory: true)
        guard !fm.fileExists(atPath: final.path), !BackupDestination.isSymbolicLink(final) else {
            throw BackupError.snapshotExists(timestamp)
        }

        let staging = try destination.makeStagingFolder()
        do {
            let databaseFile = staging.appendingPathComponent(Self.databaseFileName)
            try database.writeWithoutTransaction { db in
                try db.execute(sql: "VACUUM INTO ?", arguments: [databaseFile.path])
            }
            try afterSnapshot()

            let references = try Self.assetReferences(inSnapshotAt: databaseFile)
            for name in references.photos {
                try fm.copyImmutableAsset(
                    named: name, from: photosFolder, to: destination.photosFolder)
            }
            for name in references.branding {
                try fm.copyImmutableAsset(
                    named: name, from: brandingFolder, to: destination.brandingFolder)
            }

            try BackupDestination.writeMarker(timestamp, in: staging)
            try fm.removeItem(at: staging.appendingPathComponent(BackupDestination.stagingMarker))
            try fm.moveItem(at: staging, to: final)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }

        let snapshots = try destination.snapshots()
        var keep = retention.keep(snapshots.map(\.timestamp), now: timestamp)
        keep.insert(timestamp)
        if let newest = snapshots.last { keep.insert(newest.timestamp) }
        var pruned: [Timestamp] = []
        for snapshot in snapshots where !keep.contains(snapshot.timestamp) {
            try fm.removeItem(at: snapshot.folder)
            pruned.append(snapshot.timestamp)
        }
        return BackupReport(
            snapshot: BackupSnapshot(timestamp: timestamp, folder: final, destination: destination),
            pruned: pruned)
    }

    /// Opens a backup as an event whose photos and branding resolve from the backup destination.
    public static func open(backup snapshot: BackupSnapshot) throws -> EventStore {
        let database = try openDatabase(at: snapshot.folder)
        return EventStore(
            folder: snapshot.folder, database: database,
            photosFolder: snapshot.destination.photosFolder,
            brandingFolder: snapshot.destination.brandingFolder)
    }

    private static func assetReferences(inSnapshotAt file: URL) throws -> (
        photos: [String], branding: [String]
    ) {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: file.path, configuration: configuration)
        defer { try? queue.close() }
        return try queue.read { db in
            let photos = try String.fetchAll(
                db,
                sql: """
                    SELECT original_file FROM photo
                    UNION SELECT crop_file FROM photo WHERE crop_file IS NOT NULL
                    ORDER BY 1
                    """)
            let branding = try String.fetchAll(
                db, sql: "SELECT logo_file FROM event WHERE logo_file IS NOT NULL")
            return (photos, branding)
        }
    }
}

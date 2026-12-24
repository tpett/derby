import Foundation
import GRDB

struct BackupHooks {
    var afterSnapshot: () throws -> Void = {}
    var beforePublish: (URL) throws -> Void = { _ in }
}

extension EventStore {
    /// Snapshots the database with `VACUUM INTO`, copies exactly the photo and branding files that
    /// snapshot references, publishes it, then prunes what retention no longer keeps.
    @discardableResult
    public func backup(
        to destination: BackupDestination, at timestamp: Timestamp,
        retention: RetentionPolicy = .standard
    ) throws -> BackupReport {
        try performBackup(to: destination, at: timestamp, retention: retention)
    }

    @discardableResult
    func performBackup(
        to destination: BackupDestination, at timestamp: Timestamp,
        retention: RetentionPolicy = .standard, waitForLock: Bool = true,
        hooks: BackupHooks = BackupHooks()
    ) throws -> BackupReport {
        guard timestamp.microsecondsSinceEpoch >= 0 else {
            throw BackupError.invalidTimestamp(timestamp)
        }
        return try destination.withLock(wait: waitForLock) {
            try backupLocked(to: destination, at: timestamp, retention: retention, hooks: hooks)
        }
    }

    private func backupLocked(
        to destination: BackupDestination, at timestamp: Timestamp, retention: RetentionPolicy,
        hooks: BackupHooks
    ) throws -> BackupReport {
        let fm = FileManager.default
        let start = Date()
        try destination.prepare()
        try destination.removeStaleStagingFolders(createdBefore: start)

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
            try hooks.afterSnapshot()

            let references = try BackupAssets.references(inSnapshotAt: databaseFile)
            for name in references.photos {
                try fm.copyImmutableAsset(
                    named: name, from: photosFolder, to: destination.photosFolder)
            }
            for name in references.branding {
                try fm.copyImmutableAsset(
                    named: name, from: brandingFolder, to: destination.brandingFolder)
            }

            try BackupDestination.writeMarker(timestamp, in: staging)
            try hooks.beforePublish(staging)
            try fm.moveItem(at: staging, to: final)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        try fm.removeItem(at: final.appendingPathComponent(BackupDestination.stagingMarker))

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
}

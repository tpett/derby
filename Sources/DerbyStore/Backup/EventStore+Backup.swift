import Foundation
import GRDB

extension EventStore {
    /// Writes a consistent snapshot with `VACUUM INTO`, copies assets the destination lacks, then
    /// prunes snapshots the retention policy no longer keeps.
    @discardableResult
    public func backup(
        to destination: BackupDestination, at timestamp: Timestamp,
        retention: RetentionPolicy = .standard
    ) throws -> BackupReport {
        guard timestamp.microsecondsSinceEpoch >= 0 else {
            throw BackupError.invalidTimestamp(timestamp)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.snapshotsFolder, withIntermediateDirectories: true)
        try removeUnfinishedSnapshots(in: destination)

        let name = BackupDestination.snapshotName(timestamp)
        let final = destination.snapshotsFolder.appendingPathComponent(name, isDirectory: true)
        guard !fm.fileExists(atPath: final.path) else {
            throw BackupError.snapshotExists(timestamp)
        }

        try fm.copyAssets(from: photosFolder, to: destination.photosFolder)
        try fm.copyAssets(from: brandingFolder, to: destination.brandingFolder)

        let partial = destination.snapshotsFolder.appendingPathComponent(
            name + BackupDestination.partialSuffix, isDirectory: true)
        do {
            try fm.createDirectory(at: partial, withIntermediateDirectories: false)
            let target = partial.appendingPathComponent(Self.databaseFileName).path
            try database.writeWithoutTransaction { db in
                try db.execute(sql: "VACUUM INTO ?", arguments: [target])
            }
            try fm.moveItem(at: partial, to: final)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }

        let snapshots = try destination.snapshots()
        let keep = retention.keep(snapshots.map(\.timestamp), now: timestamp)
        var pruned: [Timestamp] = []
        for snapshot in snapshots where !keep.contains(snapshot.timestamp) {
            try fm.removeItem(at: snapshot.folder)
            pruned.append(snapshot.timestamp)
        }
        return BackupReport(
            snapshot: BackupSnapshot(timestamp: timestamp, folder: final, destination: destination),
            pruned: pruned)
    }

    private func removeUnfinishedSnapshots(in destination: BackupDestination) throws {
        let fm = FileManager.default
        for name in try fm.contentsOfDirectory(atPath: destination.snapshotsFolder.path)
        where name.hasSuffix(BackupDestination.partialSuffix) {
            try fm.removeItem(at: destination.snapshotsFolder.appendingPathComponent(name))
        }
    }
}

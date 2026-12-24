import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct BackupSafetyTests {
    func snapshotName(_ micros: Int64) -> String { BackupDestination.snapshotName(at(micros)) }

    @Test func foreignPartialEntriesAreNeverDeleted() throws {
        try withBackupFixture { store, destination, _ in
            let foreign = destination.snapshotsFolder.appendingPathComponent("holiday-photos.partial")
            try writeFile(foreign, "keep.txt", "mine")
            let lookalike = destination.snapshotsFolder.appendingPathComponent(snapshotName(1) + ".partial")
            try writeFile(lookalike, "keep.txt", "mine")
            try store.backup(to: destination, at: at(hour))
            #expect(try fileNames(foreign) == ["keep.txt"])
            #expect(try fileNames(lookalike) == ["keep.txt"])
        }
    }

    @Test func ownedStagingLeftByACrashIsCleanedUp() throws {
        try withBackupFixture { store, destination, _ in
            let stale = try destination.makeStagingFolder()
            #expect(FileManager.default.fileExists(atPath: stale.path))
            try store.backup(to: destination, at: at(2 * hour))
            #expect(!FileManager.default.fileExists(atPath: stale.path))
        }
    }

    @Test func foreignEntriesWithSnapshotLikeNamesAreNotSnapshotsAndAreNeverPruned() throws {
        try withBackupFixture { store, destination, _ in
            let fm = FileManager.default
            let bare = destination.snapshotsFolder.appendingPathComponent(snapshotName(1))
            try writeFile(bare, "notes.txt", "mine")
            let withDatabase = destination.snapshotsFolder.appendingPathComponent(snapshotName(2))
            try writeFile(withDatabase, "event.sqlite", "not mine")
            try writeFile(destination.snapshotsFolder, snapshotName(3), "a plain file")

            let policy = RetentionPolicy(
                recentCount: 1, fineInterval: hour, fineWindow: 0, coarseInterval: 1000 * hour)
            for i in 1...4 { try store.backup(to: destination, at: at(Int64(i) * 10 * hour), retention: policy) }

            #expect(try destination.snapshots().map(\.timestamp) == [at(10 * hour), at(40 * hour)])
            #expect(fm.fileExists(atPath: bare.appendingPathComponent("notes.txt").path))
            #expect(fm.fileExists(atPath: withDatabase.appendingPathComponent("event.sqlite").path))
            #expect(fm.fileExists(atPath: destination.snapshotsFolder.appendingPathComponent(snapshotName(3)).path))
        }
    }

    @Test func aSymlinkedSnapshotDirectoryIsNotFollowedOrDeleted() throws {
        try withBackupFixture { store, destination, root in
            let real = try store.backup(to: destination, at: at(hour)).snapshot
            let outside = root.appendingPathComponent("outside")
            try FileManager.default.moveItem(at: real.folder, to: outside)
            try FileManager.default.createSymbolicLink(at: real.folder, withDestinationURL: outside)
            let snapshots = try destination.snapshots()
            #expect(snapshots.isEmpty)

            let policy = RetentionPolicy(
                recentCount: 1, fineInterval: hour, fineWindow: 0, coarseInterval: 1000 * hour)
            try store.backup(to: destination, at: at(2 * hour), retention: policy)
            #expect(FileManager.default.fileExists(atPath: outside.appendingPathComponent("event.sqlite").path))
        }
    }

    @Test(arguments: ["snapshots", "assets"])
    func symlinkedDestinationSubfoldersAreRefused(name: String) throws {
        try withBackupFixture { store, destination, root in
            let outside = root.appendingPathComponent("elsewhere")
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: destination.folder, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: destination.folder.appendingPathComponent(name), withDestinationURL: outside)
            #expect(
                throws: BackupError.unsafeDestination(
                    destination.folder.appendingPathComponent(name, isDirectory: true))
            ) {
                try store.backup(to: destination, at: at(hour))
            }
            #expect(try fileNames(outside).isEmpty)
        }
    }

    @Test func aSymlinkedAssetInTheEventIsNotCopied() throws {
        try withBackupFixture { store, destination, root in
            try writeFile(root, "secret.txt", "outside")
            try FileManager.default.createSymbolicLink(
                at: store.photosFolder.appendingPathComponent("link.jpg"),
                withDestinationURL: root.appendingPathComponent("secret.txt"))
            try addPhotoRow(store, "link.jpg")
            #expect(throws: BackupError.missingAsset(path: store.photosFolder.appendingPathComponent("link.jpg").path))
            {
                try store.backup(to: destination, at: at(hour))
            }
        }
    }

    @Test func restoreLeavesAForeignSiblingNamedLikeItsOldStagingFolderAlone() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let sibling = root.appendingPathComponent("restored.derby.restoring")
            try writeFile(sibling, "keep.txt", "mine")
            try report.snapshot.restore(to: root.appendingPathComponent("restored.derby"))
            #expect(try fileNames(sibling) == ["keep.txt"])
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func failedRestoreRemovesOnlyItsOwnStaging() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            try FileManager.default.removeItem(at: report.snapshot.folder.appendingPathComponent("event.sqlite"))
            #expect(throws: (any Error).self) {
                try report.snapshot.restore(to: root.appendingPathComponent("restored.derby"))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("restored.derby").path))
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func newestSnapshotSurvivesAnyPolicy() throws {
        try withBackupFixture { store, destination, _ in
            let none = RetentionPolicy(
                recentCount: 0, fineInterval: hour, fineWindow: 0, coarseInterval: 1000 * hour)
            let first = try store.backup(to: destination, at: at(5 * hour), retention: none)
            #expect(first.pruned.isEmpty)
            #expect(FileManager.default.fileExists(atPath: first.snapshot.folder.path))
            let second = try store.backup(to: destination, at: at(50 * hour), retention: none)
            #expect(try destination.snapshots().map(\.timestamp).contains(at(50 * hour)))
            #expect(!second.pruned.contains(at(50 * hour)))
        }
    }

    @Test func aBackupOlderThanExistingOnesIsNeverReportedAsAPrunedGhost() throws {
        try withBackupFixture { store, destination, _ in
            let none = RetentionPolicy(
                recentCount: 0, fineInterval: hour, fineWindow: 0, coarseInterval: 1000 * hour)
            try store.backup(to: destination, at: at(50 * hour), retention: none)
            let older = try store.backup(to: destination, at: at(5 * hour), retention: none)
            #expect(FileManager.default.fileExists(atPath: older.snapshot.folder.path))
            #expect(try destination.snapshots().map(\.timestamp).contains(at(50 * hour)))
        }
    }

    @Test func overlappingBackupIsRefusedAndLeavesTheActiveStagingAlone() throws {
        try withBackupFixture { store, destination, _ in
            var busy: BackupError?
            var stagingSeenAfterSecond = false
            let report = try store.performBackup(
                to: destination, at: at(hour),
                hooks: BackupHooks(afterSnapshot: {
                    do {
                        try store.performBackup(to: destination, at: at(2 * hour), waitForLock: false)
                    } catch let error as BackupError {
                        busy = error
                    }
                    stagingSeenAfterSecond = try fileNames(destination.snapshotsFolder)
                        .contains { $0.hasPrefix(".staging-") }
                }))
            #expect(busy == .destinationBusy(destination.folder))
            #expect(stagingSeenAfterSecond)
            #expect(try destination.snapshots().map(\.timestamp) == [report.snapshot.timestamp])
        }
    }

    @Test func lockIsReleasedAfterABackupAndAfterAFailure() throws {
        try withBackupFixture { store, destination, _ in
            try store.backup(to: destination, at: at(hour))
            #expect(throws: BackupError.invalidTimestamp(at(-1))) { try store.backup(to: destination, at: at(-1)) }
            try store.performBackup(to: destination, at: at(2 * hour), waitForLock: false)
            #expect(try destination.snapshots().count == 2)
        }
    }

    @Test func stagingNewerThanTheRunningOperationIsLeftAlone() throws {
        try withBackupFixture { store, destination, _ in
            let newer = try destination.makeStagingFolder()
            try FileManager.default.setAttributes(
                [.creationDate: Date().addingTimeInterval(3600)], ofItemAtPath: newer.path)
            let older = try destination.makeStagingFolder()
            try FileManager.default.setAttributes(
                [.creationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: older.path)
            try store.backup(to: destination, at: at(hour))
            #expect(FileManager.default.fileExists(atPath: newer.path))
            #expect(!FileManager.default.fileExists(atPath: older.path))
        }
    }

    @Test func stagingKeepsItsOwnershipMarkerThroughPublication() throws {
        try withBackupFixture { store, destination, _ in
            var namesAtPublication: [String] = []
            let report = try store.performBackup(
                to: destination, at: at(hour),
                hooks: BackupHooks(beforePublish: { staging in
                    namesAtPublication = try fileNames(staging)
                }))
            #expect(namesAtPublication == ["derby-backup.json", "derby-staging", "event.sqlite"])
            #expect(try fileNames(report.snapshot.folder) == ["derby-backup.json", "event.sqlite"])
        }
    }

    @Test func aFailureBeforePublicationLeavesNoSnapshotAndNoOrphan() throws {
        struct Boom: Error {}
        try withBackupFixture { store, destination, _ in
            #expect(throws: Boom.self) {
                try store.performBackup(
                    to: destination, at: at(hour),
                    hooks: BackupHooks(beforePublish: { _ in throw Boom() }))
            }
            let leftovers = try fileNames(destination.snapshotsFolder)
            #expect(leftovers.isEmpty)
        }
    }

    @Test func stagingAbandonedAfterTheMarkerStepIsStillRecognisedAndCleaned() throws {
        try withBackupFixture { store, destination, _ in
            let abandoned = try destination.makeStagingFolder()
            try BackupDestination.writeMarker(at(hour), in: abandoned)
            try store.backup(to: destination, at: at(2 * hour))
            #expect(!FileManager.default.fileExists(atPath: abandoned.path))
            #expect(try destination.snapshots().map(\.timestamp) == [at(2 * hour)])
        }
    }
}

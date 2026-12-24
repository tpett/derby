import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct BackupSnapshotTests {
    func withBackupFixture<T>(_ body: (EventStore, BackupDestination, URL) throws -> T) throws -> T {
        try withTemporaryFolder { root in
            let store = try EventStore.create(at: root.appendingPathComponent("live.derby"))
            defer { try? store.close() }
            let destination = BackupDestination(folder: root.appendingPathComponent("Backups"))
            return try body(store, destination, root)
        }
    }

    func setTitle(_ store: EventStore, _ title: String) throws {
        try store.database.write { try $0.execute(sql: "UPDATE event SET title = ?", arguments: [title]) }
    }

    func title(_ store: EventStore) throws -> String? {
        try store.database.read { try String.fetchOne($0, sql: "SELECT title FROM event") }
    }

    @Test func backupOpensAsAnEventWithTheLiveData() throws {
        try withBackupFixture { store, destination, _ in
            try setTitle(store, "Spring Derby")
            let report = try store.backup(to: destination, at: at(5 * hour))
            let copy = try EventStore.open(at: report.snapshot.folder)
            defer { try? copy.close() }
            #expect(try title(copy) == "Spring Derby")
            #expect(
                try copy.database.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM level") }
                    == Level.defaults.count)
        }
    }

    @Test func backupIsAPointInTimeNotALiveLink() throws {
        try withBackupFixture { store, destination, _ in
            try setTitle(store, "Before")
            let first = try store.backup(to: destination, at: at(hour))
            try setTitle(store, "After")
            let second = try store.backup(to: destination, at: at(2 * hour))
            let old = try EventStore.open(at: first.snapshot.folder)
            let new = try EventStore.open(at: second.snapshot.folder)
            defer {
                try? old.close()
                try? new.close()
            }
            #expect(try title(old) == "Before")
            #expect(try title(new) == "After")
            #expect(try title(store) == "After")
        }
    }

    @Test func backupDoesNotCopyTheLiveFolderOrItsWALFiles() throws {
        try withBackupFixture { store, destination, _ in
            let report = try store.backup(to: destination, at: at(hour))
            #expect(try fileNames(report.snapshot.folder) == ["event.sqlite"])
        }
    }

    @Test func photoSharedByThreeSnapshotsIsStoredOnce() throws {
        try withBackupFixture { store, destination, _ in
            try writeFile(store.photosFolder, "car-1.jpg", "original bytes")
            try writeFile(store.photosFolder, "car-1-crop.jpg", "crop bytes")
            for i in 1...3 { try store.backup(to: destination, at: at(Int64(i) * hour)) }

            #expect(try destination.snapshots().count == 3)
            let stored = try fileNames(destination.photosFolder)
            #expect(stored == ["car-1-crop.jpg", "car-1.jpg"])
            let copied = try Data(contentsOf: destination.photosFolder.appendingPathComponent("car-1.jpg"))
            #expect(copied == Data("original bytes".utf8))
            for snapshot in try destination.snapshots() {
                #expect(!FileManager.default.fileExists(atPath: snapshot.folder.appendingPathComponent("photos").path))
            }
        }
    }

    @Test func existingBackedUpPhotoIsNotCopiedAgain() throws {
        try withBackupFixture { store, destination, _ in
            try writeFile(store.photosFolder, "car-1.jpg", "original bytes")
            try store.backup(to: destination, at: at(hour))
            let stored = destination.photosFolder.appendingPathComponent("car-1.jpg")
            try Data("sentinel".utf8).write(to: stored)
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try Data(contentsOf: stored) == Data("sentinel".utf8))
        }
    }

    @Test func laterPhotosAreAddedAndNeverRemovedFromTheDestination() throws {
        try withBackupFixture { store, destination, _ in
            try writeFile(store.photosFolder, "a.jpg", "a")
            try store.backup(to: destination, at: at(hour))
            try FileManager.default.removeItem(at: store.photosFolder.appendingPathComponent("a.jpg"))
            try writeFile(store.photosFolder, "b.jpg", "b")
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try fileNames(destination.photosFolder) == ["a.jpg", "b.jpg"])
        }
    }

    @Test func brandingAssetsAreSharedTheSameWay() throws {
        try withBackupFixture { store, destination, _ in
            try writeFile(store.brandingFolder, "logo.png", "logo")
            try store.backup(to: destination, at: at(hour))
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try fileNames(destination.brandingFolder) == ["logo.png"])
        }
    }

    @Test func eventWithoutPhotosBacksUp() throws {
        try withBackupFixture { store, destination, _ in
            try store.backup(to: destination, at: at(hour))
            #expect(try fileNames(destination.photosFolder).isEmpty)
        }
    }

    @Test func restoreRebuildsAnEventWithItsPhotosWithoutTheSource() throws {
        try withBackupFixture { store, destination, root in
            try setTitle(store, "Restorable")
            try writeFile(store.photosFolder, "car-1.jpg", "original bytes")
            try writeFile(store.brandingFolder, "logo.png", "logo")
            let report = try store.backup(to: destination, at: at(hour))
            try store.close()
            try FileManager.default.removeItem(at: store.folder)

            let target = root.appendingPathComponent("restored.derby")
            try report.snapshot.restore(to: target)
            let restored = try EventStore.open(at: target)
            defer { try? restored.close() }
            #expect(try title(restored) == "Restorable")
            #expect(
                try Data(contentsOf: restored.photosFolder.appendingPathComponent("car-1.jpg"))
                    == Data("original bytes".utf8))
            #expect(try fileNames(restored.brandingFolder) == ["logo.png"])
        }
    }

    @Test func restoreRefusesAnExistingFolder() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("taken.derby")
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            #expect(throws: BackupError.self) { try report.snapshot.restore(to: target) }
        }
    }

    @Test func snapshotsListOldestFirstAndCarryTheirTimestamps() throws {
        try withBackupFixture { store, destination, _ in
            for micros in [3 * hour, hour, 2 * hour] { try store.backup(to: destination, at: at(micros)) }
            #expect(try destination.snapshots().map(\.timestamp) == [at(hour), at(2 * hour), at(3 * hour)])
        }
    }

    @Test func emptyDestinationHasNoSnapshots() throws {
        try withTemporaryFolder { root in
            let none = BackupDestination(folder: root.appendingPathComponent("none"))
            let snapshots = try none.snapshots()
            #expect(snapshots.isEmpty)
        }
    }

    @Test func foreignEntriesInTheDestinationAreIgnored() throws {
        try withBackupFixture { store, destination, _ in
            try store.backup(to: destination, at: at(hour))
            try writeFile(destination.snapshotsFolder, "notes.txt", "x")
            try FileManager.default.createDirectory(
                at: destination.snapshotsFolder.appendingPathComponent("backup-abc.derby"),
                withIntermediateDirectories: true)
            #expect(try destination.snapshots().count == 1)
        }
    }

    @Test func duplicateTimestampIsRefusedAndLeavesTheFirstIntact() throws {
        try withBackupFixture { store, destination, _ in
            try setTitle(store, "First")
            try store.backup(to: destination, at: at(hour))
            try setTitle(store, "Second")
            #expect(throws: BackupError.snapshotExists(at(hour))) {
                try store.backup(to: destination, at: at(hour))
            }
            let snapshot = try #require(destination.snapshots().first)
            let copy = try EventStore.open(at: snapshot.folder)
            defer { try? copy.close() }
            #expect(try title(copy) == "First")
            #expect(try fileNames(destination.snapshotsFolder).count == 1)
        }
    }

    @Test func negativeTimestampIsRefused() throws {
        try withBackupFixture { store, destination, _ in
            #expect(throws: BackupError.invalidTimestamp(at(-1))) {
                try store.backup(to: destination, at: at(-1))
            }
            let snapshots = try destination.snapshots()
            #expect(snapshots.isEmpty)
        }
    }

    @Test func staleUnfinishedSnapshotsAreNotListedAndAreCleanedUp() throws {
        try withBackupFixture { store, destination, _ in
            let stale = destination.snapshotsFolder.appendingPathComponent("backup-00000000000000000001.derby.partial")
            try writeFile(stale, "event.sqlite", "half")
            #expect(try destination.snapshots().isEmpty)
            try store.backup(to: destination, at: at(hour))
            #expect(!FileManager.default.fileExists(atPath: stale.path))
        }
    }

    @Test func backupPrunesByRetentionAndKeepsPhotos() throws {
        try withBackupFixture { store, destination, _ in
            try writeFile(store.photosFolder, "car-1.jpg", "bytes")
            let policy = RetentionPolicy(
                recentCount: 2, fineInterval: 15 * minute, fineWindow: hour, coarseInterval: hour)
            var last: BackupReport?
            for i in 0..<5 {
                last = try store.backup(to: destination, at: at(Int64(i) * 20 * hour), retention: policy)
            }
            let remaining = try destination.snapshots().map(\.timestamp)
            #expect(remaining == [at(0), at(20 * hour), at(40 * hour), at(60 * hour), at(80 * hour)])
            #expect(last?.pruned.isEmpty == true)

            let tight = RetentionPolicy(
                recentCount: 2, fineInterval: hour, fineWindow: 0, coarseInterval: 1000 * hour)
            let report = try store.backup(to: destination, at: at(100 * hour), retention: tight)
            #expect(report.pruned == [at(20 * hour), at(40 * hour), at(60 * hour)])
            #expect(try destination.snapshots().map(\.timestamp) == [at(0), at(80 * hour), at(100 * hour)])
            #expect(try fileNames(destination.photosFolder) == ["car-1.jpg"])
        }
    }
}

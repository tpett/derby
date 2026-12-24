import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct BackupSnapshotTests {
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
            #expect(try fileNames(report.snapshot.folder) == ["derby-backup.json", "event.sqlite"])
        }
    }

    @Test func photoSharedByThreeSnapshotsIsStoredOnce() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg", crop: "car-1-crop.jpg", bytes: "original bytes")
            for i in 1...3 { try store.backup(to: destination, at: at(Int64(i) * hour)) }

            #expect(try destination.snapshots().count == 3)
            #expect(try fileNames(destination.photosFolder) == ["car-1-crop.jpg", "car-1.jpg"])
            let copied = try Data(contentsOf: destination.photosFolder.appendingPathComponent("car-1.jpg"))
            #expect(copied == Data("original bytes".utf8))
            for snapshot in try destination.snapshots() {
                #expect(!FileManager.default.fileExists(atPath: snapshot.folder.appendingPathComponent("photos").path))
            }
        }
    }

    @Test func existingBackedUpPhotoIsNotCopiedAgain() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg", bytes: "original bytes")
            try store.backup(to: destination, at: at(hour))
            let stored = destination.photosFolder.appendingPathComponent("car-1.jpg")
            try Data("ORIGINAL BYTES".utf8).write(to: stored)
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try Data(contentsOf: stored) == Data("ORIGINAL BYTES".utf8))
        }
    }

    @Test func destinationAssetOfADifferentSizeIsRefused() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg", bytes: "original bytes")
            try store.backup(to: destination, at: at(hour))
            try Data("short".utf8).write(to: destination.photosFolder.appendingPathComponent("car-1.jpg"))
            #expect(throws: BackupError.assetMismatch("car-1.jpg")) {
                try store.backup(to: destination, at: at(2 * hour))
            }
            #expect(try destination.snapshots().count == 1)
        }
    }

    @Test func laterPhotosAreAddedAndNeverRemovedFromTheDestination() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "a.jpg")
            try store.backup(to: destination, at: at(hour))
            try FileManager.default.removeItem(at: store.photosFolder.appendingPathComponent("a.jpg"))
            try store.database.write { try $0.execute(sql: "DELETE FROM photo") }
            try addPhoto(store, "b.jpg")
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try fileNames(destination.photosFolder) == ["a.jpg", "b.jpg"])
        }
    }

    @Test func onlyAssetsTheSnapshotReferencesAreCopied() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "a.jpg")
            try writeFile(store.photosFolder, "orphan.jpg", "x")
            try store.backup(to: destination, at: at(hour))
            #expect(try fileNames(destination.photosFolder) == ["a.jpg"])
        }
    }

    @Test func photoSavedAfterTheSnapshotIsNeitherCopiedNorReferenced() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "a.jpg")
            let report = try store.performBackup(
                to: destination, at: at(hour),
                hooks: BackupHooks(afterSnapshot: { try addPhoto(store, "late.jpg") }))
            #expect(try fileNames(destination.photosFolder) == ["a.jpg"])
            let copy = try EventStore.open(at: report.snapshot.folder)
            defer { try? copy.close() }
            let files = try copy.database.read { try String.fetchAll($0, sql: "SELECT original_file FROM photo") }
            #expect(files == ["a.jpg"])

            try store.backup(to: destination, at: at(2 * hour))
            #expect(try fileNames(destination.photosFolder) == ["a.jpg", "late.jpg"])
        }
    }

    @Test func referencedAssetMissingFromTheEventFailsWithoutPublishing() throws {
        try withBackupFixture { store, destination, _ in
            try addPhotoRow(store, "ghost.jpg")
            #expect(throws: BackupError.missingAsset(path: store.photosFolder.appendingPathComponent("ghost.jpg").path))
            {
                try store.backup(to: destination, at: at(hour))
            }
            let snapshots = try destination.snapshots()
            #expect(snapshots.isEmpty)
        }
    }

    @Test(arguments: ["../escape.jpg", "sub/dir.jpg", "/abs.jpg", "", ".."])
    func assetNamesThatEscapeTheAssetFolderAreRefused(name: String) throws {
        try withBackupFixture { store, destination, root in
            try writeFile(root, "escape.jpg", "outside")
            try addPhotoRow(store, name)
            #expect(throws: BackupError.invalidAssetName(name)) {
                try store.backup(to: destination, at: at(hour))
            }
            let snapshots = try destination.snapshots()
            #expect(snapshots.isEmpty)
        }
    }

    @Test func brandingLogoIsSharedTheSameWay() throws {
        try withBackupFixture { store, destination, _ in
            try setLogo(store, "logo.png")
            try writeFile(store.brandingFolder, "unreferenced.png", "x")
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

    @Test func openingABackupResolvesPhotosFromTheDestinationWithoutTheSource() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg", bytes: "original bytes")
            try setLogo(store, "logo.png")
            let report = try store.backup(to: destination, at: at(hour))
            try store.close()
            try FileManager.default.removeItem(at: store.folder)

            let opened = try EventStore.open(backup: report.snapshot)
            defer { try? opened.close() }
            let file = try opened.database.read { try String.fetchOne($0, sql: "SELECT original_file FROM photo") }
            let photo = opened.photosFolder.appendingPathComponent(try #require(file))
            #expect(try Data(contentsOf: photo) == Data("original bytes".utf8))
            let logo = opened.brandingFolder.appendingPathComponent("logo.png")
            #expect(try Data(contentsOf: logo) == Data("logo".utf8))
        }
    }

    @Test func restoreRebuildsAnEventWithItsPhotosWithoutTheSource() throws {
        try withBackupFixture { store, destination, root in
            try setTitle(store, "Restorable")
            try addPhoto(store, "car-1.jpg", crop: "car-1-crop.jpg", bytes: "original bytes")
            try addPhoto(store, ".portrait.jpg", bytes: "dot")
            try setLogo(store, "logo.png")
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
            #expect(try fileNames(restored.photosFolder) == [".portrait.jpg", "car-1-crop.jpg", "car-1.jpg"])
            #expect(try fileNames(restored.brandingFolder) == ["logo.png"])
        }
    }

    @Test func restoreCopiesOnlyTheAssetsItsSnapshotReferences() throws {
        try withBackupFixture { store, destination, root in
            try addPhoto(store, "old.jpg")
            let first = try store.backup(to: destination, at: at(hour))
            try store.database.write { try $0.execute(sql: "DELETE FROM photo") }
            try addPhoto(store, "new.jpg")
            try store.backup(to: destination, at: at(2 * hour))

            let target = root.appendingPathComponent("restored.derby")
            try first.snapshot.restore(to: target)
            #expect(try fileNames(target.appendingPathComponent("photos")) == ["old.jpg"])
        }
    }

    @Test func restoreFailsBeforePublishingWhenAReferencedAssetIsGone() throws {
        try withBackupFixture { store, destination, root in
            try addPhoto(store, ".portrait.jpg")
            try setLogo(store, "logo.png")
            let report = try store.backup(to: destination, at: at(hour))
            let gone = destination.brandingFolder.appendingPathComponent("logo.png")
            try FileManager.default.removeItem(at: gone)

            let target = root.appendingPathComponent("restored.derby")
            #expect(throws: BackupError.missingAsset(path: gone.path)) {
                try report.snapshot.restore(to: target)
            }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func sourcePhotoMayDisappearOnceItsCopyIsInTheDestination() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg", bytes: "original bytes")
            try store.backup(to: destination, at: at(hour))
            try FileManager.default.removeItem(at: store.photosFolder.appendingPathComponent("car-1.jpg"))
            try store.backup(to: destination, at: at(2 * hour))
            #expect(try destination.snapshots().count == 2)
        }
    }

    @Test func missingEverywhereReportsAPathAndARemediation() throws {
        try withBackupFixture { store, destination, _ in
            try addPhotoRow(store, "ghost.jpg")
            let path = store.photosFolder.appendingPathComponent("ghost.jpg").path
            do {
                try store.backup(to: destination, at: at(hour))
                Issue.record("expected a failure")
            } catch let error as BackupError {
                #expect(error == .missingAsset(path: path))
                let message = try #require(error.errorDescription)
                #expect(message.contains(path))
                #expect(message.contains("never been backed up"))
                #expect(try #require(error.recoverySuggestion).contains("photo record"))
            }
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

    @Test func backupPrunesByRetentionAndKeepsPhotos() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car-1.jpg")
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

    @Test func photosAndLogoCreatedByTheStoreBackUpAndRestoreUnderTheirStoredPaths() throws {
        try withBackupFixture { store, destination, root in
            let photo = try savePhotoThroughStore(store, number: 1)
            let logo = try setLogoLikeTheEngine(store)
            let report = try store.backup(to: destination, at: at(hour))
            let fm = FileManager.default
            let photoNames = try fileNames(destination.photosFolder)
            #expect(photoNames == [photo.original, photo.crop].map { ($0 as NSString).lastPathComponent }.sorted())
            #expect(try fileNames(destination.brandingFolder) == [(logo as NSString).lastPathComponent])

            let target = root.appendingPathComponent("restored.derby")
            try report.snapshot.restore(to: target)
            for path in [photo.original, photo.crop, logo] {
                #expect(fm.fileExists(atPath: target.appendingPathComponent(path).path))
            }
        }
    }
}

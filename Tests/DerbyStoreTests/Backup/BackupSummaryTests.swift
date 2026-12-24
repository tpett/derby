import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct BackupSummaryTests {
    private func corrupt(_ snapshot: BackupSnapshot) throws {
        try Data("not a database".utf8).write(
            to: snapshot.folder.appendingPathComponent(EventStore.databaseFileName))
    }

    private func markNewer(_ snapshot: BackupSnapshot) throws {
        let queue = try DatabaseQueue(
            path: snapshot.folder.appendingPathComponent(EventStore.databaseFileName).path)
        try queue.write {
            try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')")
        }
        try queue.close()
    }

    @Test func summariesListNewestFirstWithTitleAndSize() throws {
        try withBackupFixture { store, destination, _ in
            try setTitle(store, "Spring Derby")
            try store.backup(to: destination, at: at(hour))
            try setTitle(store, "Fall Derby")
            let second = try store.backup(to: destination, at: at(2 * hour))
            let summaries = try destination.summaries()
            #expect(summaries.map(\.title) == ["Fall Derby", "Spring Derby"])
            #expect(summaries.map(\.snapshot.timestamp) == [at(2 * hour), at(hour)])
            let size = try second.snapshot.folder.appendingPathComponent(EventStore.databaseFileName)
                .resourceValues(forKeys: [.fileSizeKey]).fileSize
            #expect(summaries[0].sizeBytes == Int64(size ?? -1))
            #expect(summaries[0].state == .restorable)
        }
    }

    @Test func sizeIncludesTheAssetsTheSnapshotReferences() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car.jpg", bytes: "12345")
            let report = try store.backup(to: destination, at: at(hour))
            let database = try report.snapshot.folder.appendingPathComponent(EventStore.databaseFileName)
                .resourceValues(forKeys: [.fileSizeKey]).fileSize
            #expect(report.snapshot.summary().sizeBytes == Int64(database ?? -1) + 5)
        }
    }

    @Test func summariesOfAMissingDestinationAreEmpty() throws {
        try withTemporaryFolder { root in
            let summaries = try BackupDestination(folder: root.appendingPathComponent("Nope")).summaries()
            #expect(summaries.isEmpty)
        }
    }

    @Test func aNewerSchemaSnapshotIsListedButNotRestorable() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            try markNewer(report.snapshot)
            #expect(report.snapshot.summary().state == .newerSchema)
            let target = root.appendingPathComponent("restored.derby")
            #expect(throws: BackupError.newerSchema(at(hour))) { try report.snapshot.restore(to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
        }
    }

    @Test func aCorruptSnapshotIsListedAndRestoreFailsTyped() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            try corrupt(report.snapshot)
            let summary = report.snapshot.summary()
            #expect(summary.state == .unreadable)
            #expect(summary.title == "")
            let target = root.appendingPathComponent("restored.derby")
            #expect(throws: BackupError.corruptSnapshot(at(hour))) { try report.snapshot.restore(to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
        }
    }

    @Test func aMissingAssetIsReportedBeforeAnyRestore() throws {
        try withBackupFixture { store, destination, _ in
            try addPhoto(store, "car.jpg")
            let report = try store.backup(to: destination, at: at(hour))
            let asset = destination.photosFolder.appendingPathComponent("car.jpg")
            try FileManager.default.removeItem(at: asset)
            #expect(report.snapshot.summary().state == .missingAsset(path: asset.path))
        }
    }
}

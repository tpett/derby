import Foundation
import GRDB
import Testing

@testable import DerbyStore

private func tree(_ root: URL) throws -> [String: Data] {
    var result: [String: Data] = [:]
    let base = root.resolvingSymlinksInPath().path
    let walker = FileManager.default.enumerator(at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: nil)
    while let url = walker?.nextObject() as? URL {
        let path = url.resolvingSymlinksInPath().path
        let relative = String(path.dropFirst(base.count))
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        result[relative] = isDirectory.boolValue ? Data() : try Data(contentsOf: url)
    }
    return result
}

private struct Boom: Error, Equatable {}

struct BackupRestoreSafetyTests {
    @Test func listingAndRestoringLeaveTheBackupByteIdentical() throws {
        try withBackupFixture { store, destination, root in
            try addPhoto(store, "car.jpg")
            try setLogo(store, "logo.png")
            let report = try store.backup(to: destination, at: at(hour))
            let before = try tree(destination.folder)
            _ = try destination.summaries()
            try report.snapshot.restore(to: root.appendingPathComponent("restored.derby"))
            #expect(try tree(destination.folder) == before)
        }
    }

    @Test func aNonEmptyWALBesideASnapshotIsRefusedAsCorruptAndNothingIsWritten() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            try Data("pending frames".utf8).write(
                to: report.snapshot.folder.appendingPathComponent("event.sqlite-wal"))
            let before = try tree(destination.folder)
            #expect(report.snapshot.summary().state == .unreadable)
            let target = root.appendingPathComponent("restored.derby")
            #expect(throws: BackupError.corruptSnapshot(at(hour))) { try report.snapshot.restore(to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(try tree(destination.folder) == before)
        }
    }

    @Test func aPageCorruptedSnapshotFailsIntegrityBeforeAnythingIsPublished() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let file = report.snapshot.folder.appendingPathComponent("event.sqlite")
            var bytes = try Data(contentsOf: file)
            let pageSize = Int(bytes[16]) << 8 | Int(bytes[17])
            let size = pageSize == 1 ? 65536 : pageSize
            let last = bytes.count - size
            bytes.replaceSubrange(last..<bytes.count, with: Data(repeating: 0xFF, count: size))
            try bytes.write(to: file)
            let target = root.appendingPathComponent("restored.derby")
            #expect(throws: BackupError.corruptSnapshot(at(hour))) { try report.snapshot.restore(to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func restoreRefusesATargetInsideTheBackupAndCreatesNothing() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let alias = root.appendingPathComponent("alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: destination.folder)
            let before = try tree(destination.folder)
            for target in [
                destination.folder.appendingPathComponent("new.derby"),
                destination.snapshotsFolder.appendingPathComponent("deep/new.derby"),
                alias.appendingPathComponent("new.derby"),
            ] {
                #expect(throws: BackupError.restoreTargetInsideBackup(target)) {
                    try report.snapshot.restore(to: target)
                }
                #expect(destination.contains(target))
            }
            #expect(try tree(destination.folder) == before)
            #expect(!destination.contains(root.appendingPathComponent("elsewhere.derby")))
        }
    }

    @Test func aFailureAfterStagedCopyingBeganLeavesNothingBehind() throws {
        try withBackupFixture { store, destination, root in
            try addPhoto(store, "car.jpg")
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("restored.derby")
            let hooks = RestoreHooks(afterDatabaseCopied: { _ in throw Boom() })
            #expect(throws: Boom()) { try report.snapshot.restore(to: target, hooks: hooks) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func aFailureImmediatelyBeforePublicationLeavesNothingBehind() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("restored.derby")
            let hooks = RestoreHooks(beforePublish: { _ in throw Boom() })
            #expect(throws: Boom()) { try report.snapshot.restore(to: target, hooks: hooks) }
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func aTargetCreatedAfterTheExistenceCheckKeepsItsContents() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("restored.derby")
            let hooks = RestoreHooks(beforePublish: { _ in try writeFile(target, "mine.txt", "mine") })
            #expect(throws: BackupError.restoreTargetExists(target)) {
                try report.snapshot.restore(to: target, hooks: hooks)
            }
            #expect(try fileNames(target) == ["mine.txt"])
            #expect(try String(contentsOf: target.appendingPathComponent("mine.txt"), encoding: .utf8) == "mine")
            #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
        }
    }

    @Test func aVolumeWithoutExclusiveRenameFailsClosedAndPublishesNothing() throws {
        try withBackupFixture { store, destination, root in
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("restored.derby")
            for code in [ENOTSUP, EINVAL] {
                let hooks = RestoreHooks(exclusiveRename: { _, _ in
                    errno = code
                    return -1
                })
                #expect(throws: BackupError.exclusiveRenameUnsupported(target)) {
                    try report.snapshot.restore(to: target, hooks: hooks)
                }
                #expect(!FileManager.default.fileExists(atPath: target.path))
                #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
            }
        }
    }

    @Test func cancellationBeforePublicationPublishesNothing() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-cancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try EventStore.create(at: root.appendingPathComponent("live.derby"))
        defer { try? store.close() }
        let destination = BackupDestination(folder: root.appendingPathComponent("Backups"))
        let snapshot = try store.backup(to: destination, at: at(hour)).snapshot
        let target = root.appendingPathComponent("restored.derby")
        let hooks = RestoreHooks(afterDatabaseCopied: { _ in withUnsafeCurrentTask { $0?.cancel() } })
        let outcome = await Task { () -> Error? in
            do {
                try snapshot.restore(to: target, hooks: hooks)
                return nil
            } catch { return error }
        }.value
        #expect(outcome is CancellationError)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try fileNames(root).filter { $0.hasPrefix(".restoring") }.isEmpty)
    }
}

import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

private struct InjectedFailure: Error, Equatable {}

struct PhotoStoreTests {
    static let picture = UprightPicture(width: 1600, height: 996, left: 136, right: 136)

    static func operations(token: String = "t1") -> PhotoFileOperations {
        var operations = PhotoFileOperations.live
        operations.newToken = { token }
        return operations
    }

    func addEntry(_ store: EventStore, number: Int = 1) throws -> Int64 {
        try store.database.write { db in
            var entry = EntryRecord(
                racerName: "Test Racer", carName: "Test Car", carNumber: number, levelID: nil,
                class: .open, bodyType: .wood)
            try entry.insert(db)
            return try #require(entry.id)
        }
    }

    func photos(_ store: EventStore) throws -> [PhotoRecord] {
        try store.database.read { try PhotoRecord.fetchAll($0) }
    }

    func files(in store: EventStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.photosFolder.path).sorted()
    }

    func data(_ store: EventStore, _ path: String) throws -> Data {
        try Data(contentsOf: store.folder.appendingPathComponent(path))
    }

    @Test func savesOriginalCropAndRow() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let jpeg = makeJPEG(picture: Self.picture, orientation: 6, withLocation: true)
            let result = try store.savePhoto(
                entryID: entry, imageData: jpeg, takenAt: at(1_800_000_000_000_001),
                operations: Self.operations())
            let saved = result.record

            #expect(saved.entryID == entry)
            #expect(saved.originalFile == "photos/\(entry)-t1-original.jpg")
            #expect(saved.cropFile == "photos/\(entry)-t1-4x3.jpg")
            #expect(saved.takenAt == at(1_800_000_000_000_001))
            #expect(result.cleanupIssues.isEmpty)
            #expect(try photos(store) == [saved])

            #expect(try data(store, saved.originalFile) == jpeg)
            let crop = try data(store, try #require(saved.cropFile))
            let decoded = try #require(DecodedImage(crop))
            #expect(decoded.width == 1200)
            #expect(decoded.height == 900)
            #expect(!decoded.hasLocation)
        }
    }

    @Test func takenAtIsOptional() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let result = try store.savePhoto(
                entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1))
            #expect(result.record.takenAt == nil)
            #expect(try photos(store).first?.takenAt == nil)
        }
    }

    @Test func nonJPEGOriginalKeepsItsBytesAndItsOwnExtension() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let png = makePNG(picture: Self.picture)
            let saved = try store.savePhoto(
                entryID: entry, imageData: png, operations: Self.operations()
            ).record
            #expect(saved.originalFile == "photos/\(entry)-t1-original.png")
            #expect(try data(store, saved.originalFile) == png)
            let cropFile = try #require(saved.cropFile)
            #expect(try #require(DecodedImage(try data(store, cropFile))).typeIdentifier == "public.jpeg")
        }
    }

    @Test func eachSaveUsesFreshNamesAndNeverOverwrites() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let jpeg = makeJPEG(picture: Self.picture, orientation: 1)
            let first = try store.savePhoto(entryID: entry, imageData: jpeg).record
            let second = try store.savePhoto(entryID: entry, imageData: jpeg).record
            #expect(first.originalFile != second.originalFile)
            #expect(first.cropFile != second.cropFile)
        }
    }

    @Test func retakeReplacesTheRowAndRemovesThePreviousAssets() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let first = try store.savePhoto(
                entryID: entry, imageData: makePNG(picture: Self.picture), takenAt: at(1),
                operations: Self.operations(token: "a")
            ).record
            let secondData = makeJPEG(picture: Self.picture, orientation: 3)
            let result = try store.savePhoto(
                entryID: entry, imageData: secondData, takenAt: at(2),
                operations: Self.operations(token: "b"))
            let second = result.record

            #expect(second.id == first.id)
            #expect(try photos(store) == [second])
            #expect(try data(store, second.originalFile) == secondData)
            #expect(result.cleanupIssues.isEmpty)
            #expect(try files(in: store) == ["\(entry)-b-4x3.jpg", "\(entry)-b-original.jpg"])
        }
    }

    @Test func eachEntryGetsItsOwnPhoto() throws {
        try withStore { store in
            let a = try addEntry(store)
            let b = try addEntry(store, number: 2)
            let jpeg = makeJPEG(picture: Self.picture, orientation: 1)
            try store.savePhoto(entryID: a, imageData: jpeg)
            try store.savePhoto(entryID: b, imageData: jpeg)
            #expect(try photos(store).map(\.entryID).sorted() == [a, b].sorted())
            #expect(try files(in: store).count == 4)
        }
    }

    @Test func unknownEntryThrowsAndWritesNothing() throws {
        try withStore { store in
            #expect(throws: PhotoError.entryNotFound(99)) {
                try store.savePhoto(entryID: 99, imageData: makeJPEG(picture: Self.picture, orientation: 1))
            }
            let rows = try photos(store)
            let names = try files(in: store)
            #expect(rows.isEmpty)
            #expect(names.isEmpty)
        }
    }

    @Test func undecodableDataThrowsAndWritesNothing() throws {
        try withStore { store in
            let entry = try addEntry(store)
            #expect(throws: PhotoError.unreadableImage) {
                try store.savePhoto(entryID: entry, imageData: Data("nope".utf8))
            }
            let rows = try photos(store)
            let names = try files(in: store)
            #expect(rows.isEmpty)
            #expect(names.isEmpty)
        }
    }

    @Test(arguments: ["-4x3.jpg", "-original.png"])
    func failedFileWriteLeavesThePreviousPhotoIntact(failingSuffix: String) throws {
        try withStore { store in
            let entry = try addEntry(store)
            let oldData = makeJPEG(picture: Self.picture, orientation: 1)
            let first = try store.savePhoto(
                entryID: entry, imageData: oldData, operations: Self.operations(token: "old")
            ).record
            let oldCrop = try data(store, try #require(first.cropFile))

            var failing = Self.operations(token: "new")
            let live = PhotoFileOperations.live.write
            failing.write = { bytes, url in
                if url.lastPathComponent.hasSuffix(failingSuffix) { throw InjectedFailure() }
                try live(bytes, url)
            }
            #expect(throws: InjectedFailure.self) {
                try store.savePhoto(
                    entryID: entry, imageData: makePNG(picture: Self.picture), operations: failing)
            }

            #expect(try photos(store) == [first])
            #expect(try data(store, first.originalFile) == oldData)
            #expect(try data(store, try #require(first.cropFile)) == oldCrop)
            #expect(try files(in: store) == ["\(entry)-old-4x3.jpg", "\(entry)-old-original.jpg"])
        }
    }

    @Test func failedDatabaseWriteRemovesTheNewAssetsAndKeepsThePreviousPhoto() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let first = try store.savePhoto(
                entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1),
                operations: Self.operations(token: "old")
            ).record

            var failing = Self.operations(token: "new")
            failing.beforeCommit = { throw InjectedFailure() }
            #expect(throws: InjectedFailure.self) {
                try store.savePhoto(
                    entryID: entry, imageData: makePNG(picture: Self.picture), operations: failing)
            }

            #expect(try photos(store) == [first])
            #expect(try files(in: store) == ["\(entry)-old-4x3.jpg", "\(entry)-old-original.jpg"])
        }
    }

    @Test func failedFirstSaveLeavesNoRowAndNoFiles() throws {
        try withStore { store in
            let entry = try addEntry(store)
            var failing = Self.operations()
            failing.beforeCommit = { throw InjectedFailure() }
            #expect(throws: InjectedFailure.self) {
                try store.savePhoto(
                    entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1),
                    operations: failing)
            }
            let rows = try photos(store)
            let names = try files(in: store)
            #expect(rows.isEmpty)
            #expect(names.isEmpty)
        }
    }

    @Test func removalFailureAfterCommitIsReportedNotThrown() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let first = try store.savePhoto(
                entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1),
                operations: Self.operations(token: "old")
            ).record

            var stuck = Self.operations(token: "new")
            stuck.remove = { _ in throw InjectedFailure() }
            let result = try store.savePhoto(
                entryID: entry, imageData: makePNG(picture: Self.picture), operations: stuck)

            #expect(try photos(store) == [result.record])
            #expect(result.record.originalFile == "photos/\(entry)-new-original.png")
            let cropFile = try #require(first.cropFile)
            #expect(
                Set(result.cleanupIssues.map(\.path)) == [first.originalFile, cropFile])
            #expect(
                result.cleanupIssues.allSatisfy {
                    if case .removalFailed = $0.reason { return true } else { return false }
                })
        }
    }

    @Test(arguments: ["../outside.txt", "photos/../../outside.txt", "photos/../event.sqlite", "ABSOLUTE"])
    func cleanupNeverDeletesOutsideThePhotosFolder(stored: String) throws {
        try withStore { store in
            let entry = try addEntry(store)
            let outside = store.folder.deletingLastPathComponent().appendingPathComponent("outside.txt")
            try Data("keep".utf8).write(to: outside)
            let path = stored == "ABSOLUTE" ? outside.path : stored
            try store.database.write { db in
                var row = PhotoRecord(entryID: entry, originalFile: path, cropFile: path)
                try row.insert(db)
            }

            let result = try store.savePhoto(
                entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1),
                operations: Self.operations())

            #expect(try Data(contentsOf: outside) == Data("keep".utf8))
            #expect(FileManager.default.fileExists(atPath: store.databaseURL.path))
            #expect(result.cleanupIssues.map(\.path) == [path, path])
            #expect(result.cleanupIssues.allSatisfy { $0.reason == .outsidePhotosFolder })
            #expect(try photos(store) == [result.record])
        }
    }

    @Test func missingPreviousAssetsAreNotAnIssue() throws {
        try withStore { store in
            let entry = try addEntry(store)
            try store.database.write { db in
                var row = PhotoRecord(
                    entryID: entry, originalFile: "photos/gone-original.jpg",
                    cropFile: "photos/gone-4x3.jpg")
                try row.insert(db)
            }
            let result = try store.savePhoto(
                entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1))
            #expect(result.cleanupIssues.isEmpty)
        }
    }
}

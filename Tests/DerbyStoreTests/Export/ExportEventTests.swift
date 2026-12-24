import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct ExportEventTests {
    private func parent(_ store: EventStore) -> URL { store.folder.deletingLastPathComponent() }

    @Test func theCopyOpensAsAnEventWithTheSameData() throws {
        try withStore { store in
            try setTitle(store, "Spring 2027")
            try addRacedCar(store, number: 1, name: "Ada", times: [3_000_000, 3_000_000])
            let target = parent(store).appendingPathComponent("Export.derby")
            try store.exportEvent(to: target)
            let copy = try EventStore.open(at: target)
            defer { try? copy.close() }
            #expect(try copy.loadEngineState().event.title == "Spring 2027")
            #expect(try copy.loadEngineState().entries.map(\.racerName) == ["Ada"])
            #expect(try copy.database.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM run") } == 2)
        }
    }

    @Test func theCopyIncludesExactlyTheReferencedPhotosAndLogo() throws {
        try withStore { store in
            try addPhoto(store, "1-aa-original.png", crop: "1-aa-4x3.jpg", bytes: "orig")
            try writeFile(store.photosFolder, "unreferenced-original.png", "stale")
            try setLogo(store, "logo-bb.png", bytes: "logo")
            let target = parent(store).appendingPathComponent("Export.derby")
            try store.exportEvent(to: target)
            #expect(try fileNames(target.appendingPathComponent("photos")) == ["1-aa-4x3.jpg", "1-aa-original.png"])
            #expect(try fileNames(target.appendingPathComponent("branding")) == ["logo-bb.png"])
            #expect(
                try Data(contentsOf: target.appendingPathComponent("photos/1-aa-original.png"))
                    == Data("orig".utf8))
            let copy = try EventStore.open(at: target)
            defer { try? copy.close() }
            #expect(try fileNames(copy.photosFolder).count == 2)
        }
    }

    @Test func committedRowsStillInTheWriteAheadLogAreIncluded() throws {
        try withStore { store in
            try addRacedCar(store, number: 1, name: "Ada", times: [3_000_000])
            let target = parent(store).appendingPathComponent("Export.derby")
            try store.exportEvent(to: target)
            let copy = try EventStore.open(at: target)
            defer { try? copy.close() }
            #expect(try copy.loadEngineState().entries.count == 1)
        }
    }

    @Test func anExistingDestinationIsNeverTouched() throws {
        try withStore { store in
            let target = parent(store).appendingPathComponent("Export.derby")
            try writeFile(target, "keep.txt", "mine")
            #expect(throws: ExportError.destinationExists(target)) { try store.exportEvent(to: target) }
            #expect(try fileNames(target) == ["keep.txt"])
            let extra = try leftovers(in: parent(store), besides: ["Spring 2027.derby", "Export.derby"])
            #expect(extra.isEmpty)
        }
    }

    @Test func aMissingReferencedPhotoFailsAndLeavesNothingBehind() throws {
        try withStore { store in
            try addPhotoRow(store, "gone-original.png")
            let target = parent(store).appendingPathComponent("Export.derby")
            #expect(throws: BackupError.self) { try store.exportEvent(to: target) }
            let extra = try leftovers(in: parent(store), besides: ["Spring 2027.derby"])
            #expect(extra.isEmpty)
        }
    }

    @Test func aFailureBeforePublishLeavesNothingBehind() throws {
        try withStore { store in
            let hooks = failingHooks()
            let target = parent(store).appendingPathComponent("Export.derby")
            #expect(throws: ExportBoom.self) { try store.exportEvent(to: target, hooks: hooks) }
            let extra = try leftovers(in: parent(store), besides: ["Spring 2027.derby"])
            #expect(extra.isEmpty)
        }
    }

    @Test func theSourceEventIsUnchangedByAnExport() throws {
        try withStore { store in
            try addPhoto(store, "1-aa-original.png", bytes: "orig")
            let before = try store.loadEngineState().entries
            try store.exportEvent(to: parent(store).appendingPathComponent("Export.derby"))
            #expect(try store.loadEngineState().entries == before)
            #expect(try fileNames(store.photosFolder) == ["1-aa-original.png"])
        }
    }

    @Test func photosAndLogoCreatedByTheStoreAreExportedUnderTheirStoredPaths() throws {
        try withStore { store in
            let photo = try savePhotoThroughStore(store, number: 1)
            let logo = try setLogoLikeTheEngine(store)
            let target = parent(store).appendingPathComponent("Export.derby")
            try store.exportEvent(to: target)
            let fm = FileManager.default
            #expect(fm.fileExists(atPath: target.appendingPathComponent(photo.original).path))
            #expect(fm.fileExists(atPath: target.appendingPathComponent(photo.crop).path))
            #expect(fm.fileExists(atPath: target.appendingPathComponent(logo).path))
            let copy = try EventStore.open(at: target)
            defer { try? copy.close() }
            let stored = try copy.database.read { try PhotoRecord.fetchOne($0)?.originalFile }
            #expect(stored == photo.original)
        }
    }
}

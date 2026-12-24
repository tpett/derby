import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EnginePhotoTests {
    private func photoFiles(_ h: EngineHarness) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: h.store.photosFolder.path).sorted()
    }

    @Test func aCarWithoutAPhotoPublishesNoPhotoURL() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            #expect(h.engine.snapshot.photoURLs[id] == nil)
        }
    }

    @Test func settingAPhotoPublishesTheCropInsideThePhotosFolder() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let source = try h.writeFile("car.png", try PNGFixture.png(width: 40, height: 30))
            try await h.engine.setPhoto(id, from: source)
            let url = try #require(h.engine.snapshot.photoURLs[id])
            #expect(url.path.hasPrefix(h.store.photosFolder.path + "/"))
            #expect(url.lastPathComponent.hasSuffix("-4x3.jpg"))
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func replacingAPhotoPublishesTheNewCropAndRemovesTheOldFiles() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            try await h.engine.setPhoto(id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            let first = try #require(h.engine.snapshot.photoURLs[id])
            try await h.engine.setPhoto(id, from: try h.writeFile("b.png", try PNGFixture.png(width: 44, height: 33)))
            let second = try #require(h.engine.snapshot.photoURLs[id])
            #expect(first != second)
            #expect(try photoFiles(h).count == 2)
        }
    }

    @Test func photosBelongToTheirOwnCar() async throws {
        try await withEngine { h in
            let a = try h.engine.addEntry(details(), carNumber: 1)
            let b = try h.engine.addEntry(details(), carNumber: 2)
            try await h.engine.setPhoto(a, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            #expect(h.engine.snapshot.photoURLs[a] != nil)
            #expect(h.engine.snapshot.photoURLs[b] == nil)
        }
    }

    @Test func anUnknownCarIsRefusedAndLeavesNoFiles() async throws {
        try await withEngine { h in
            let source = try h.writeFile("car.png", try PNGFixture.png(width: 40, height: 30))
            await #expect(throws: EngineError.entryNotFound(EntryID(99))) {
                try await h.engine.setPhoto(EntryID(99), from: source)
            }
            #expect(try photoFiles(h).isEmpty)
        }
    }

    @Test func aMissingFileIsUnreadable() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let missing = h.scratch.appendingPathComponent("nope.png")
            await #expect(throws: EngineError.photoUnreadable) {
                try await h.engine.setPhoto(id, from: missing)
            }
        }
    }

    @Test func aFileThatIsNotAnImageIsUnreadable() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let source = try h.writeFile("notes.png", Data("not an image".utf8))
            await #expect(throws: EngineError.photoUnreadable) {
                try await h.engine.setPhoto(id, from: source)
            }
            #expect(try photoFiles(h).isEmpty)
        }
    }

    @Test func anImageTooSmallToCropIsRefused() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let source = try h.writeFile("tiny.png", try PNGFixture.png(width: 3, height: 2))
            await #expect(throws: EngineError.photoTooSmall) {
                try await h.engine.setPhoto(id, from: source)
            }
        }
    }

    @Test func aCancelledSetPhotoPublishesNothing() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let source = try h.writeFile("car.png", try PNGFixture.png(width: 40, height: 30))
            let task = Task { try await h.engine.setPhoto(id, from: source) }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(h.engine.snapshot.photoURLs[id] == nil)
            #expect(try photoFiles(h).isEmpty)
        }
    }
}

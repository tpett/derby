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

    private struct Boom: Error {}

    private func photoRows(_ h: EngineHarness) throws -> [AuditEntryRecord] {
        try h.rows("set-photo")
    }

    @Test func theFirstPhotoWritesOneAuditGroupForTheNewPhotoRow() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            try await h.engine.setPhoto(id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            let rows = try photoRows(h)
            #expect(rows.count == 1)
            #expect(rows[0].entity == "photo")
            #expect(rows[0].field == nil)
            #expect(rows[0].at == at(5_000))
        }
    }

    @Test func aReplacementAuditsTheChangedFilesInOneGroup() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            try await h.engine.setPhoto(id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            try await h.engine.setPhoto(id, from: try h.writeFile("b.png", try PNGFixture.png(width: 44, height: 33)))
            let second = try photoRows(h).dropFirst()
            #expect(Set(second.compactMap(\.field)) == ["original_file", "crop_file"])
            #expect(Set(second.map(\.groupID)).count == 1)
            #expect(second.allSatisfy { $0.old != nil && $0.new != nil })
        }
    }

    @Test func aFailureAfterTheRowAndAuditAreWrittenRollsBackAndRemovesTheStagedFiles() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            try await h.engine.setPhoto(id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            let kept = try photoFiles(h)
            let url = h.engine.snapshot.photoURLs[id]
            let auditCount = try h.auditRows().count
            h.engine.photoHooks.beforeCommit = { throw Boom() }
            await #expect(throws: Boom.self) {
                try await h.engine.setPhoto(
                    id, from: try h.writeFile("b.png", try PNGFixture.png(width: 44, height: 33)))
            }
            #expect(try h.auditRows().count == auditCount)
            #expect(h.engine.snapshot.photoURLs[id] == url)
            #expect(try photoFiles(h) == kept)
        }
    }

    @Test func aFailedFirstPhotoLeavesNoRowAndNoFiles() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let auditCount = try h.auditRows().count
            h.engine.photoHooks.beforeCommit = { throw Boom() }
            await #expect(throws: Boom.self) {
                try await h.engine.setPhoto(
                    id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            }
            #expect(try h.auditRows().count == auditCount)
            #expect(h.engine.snapshot.photoURLs[id] == nil)
            #expect(try photoFiles(h).isEmpty)
        }
    }

    @Test func cancellationAfterStagingCommitsNothingAndRemovesTheStagedFiles() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let auditCount = try h.auditRows().count
            let source = try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30))
            let staged = Gate()
            let release = Gate()
            h.engine.photoHooks.afterStaging = {
                await staged.open()
                await release.wait()
            }
            let task = Task { try await h.engine.setPhoto(id, from: source) }
            await staged.wait()
            #expect(try photoFiles(h).count == 2)
            task.cancel()
            await release.open()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try photoFiles(h).isEmpty)
            #expect(try auditCount == h.auditRows().count)
            #expect(h.engine.snapshot.photoURLs[id] == nil)
        }
    }

    @Test func cancellationAfterTheRowAndAuditAreWrittenRollsBackAndRemovesTheStagedFiles() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            try await h.engine.setPhoto(id, from: try h.writeFile("a.png", try PNGFixture.png(width: 40, height: 30)))
            let kept = try photoFiles(h)
            let url = h.engine.snapshot.photoURLs[id]
            let auditCount = try h.auditRows().count
            h.engine.photoHooks.beforeCommit = { withUnsafeCurrentTask { $0?.cancel() } }
            let source = try h.writeFile("b.png", try PNGFixture.png(width: 44, height: 33))
            let task = Task { try await h.engine.setPhoto(id, from: source) }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try h.auditRows().count == auditCount)
            #expect(h.engine.snapshot.photoURLs[id] == url)
            #expect(try photoFiles(h) == kept)
        }
    }

    @Test func aFileOverTheByteLimitIsRefusedByItsSize() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 4)
            let source = try h.writeFile(
                "big.png", try PNGFixture.png(paddedTo: RaceEngine.maxPhotoBytes + 1))
            await #expect(throws: EngineError.photoFileTooLarge(bytes: RaceEngine.maxPhotoBytes + 1)) {
                try await h.engine.setPhoto(id, from: source)
            }
            #expect(try photoFiles(h).isEmpty)
        }
    }
}

actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

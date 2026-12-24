import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineBackupAssetsTests {
    private func seed(_ h: EngineHarness) async throws -> EntryID {
        let id = try h.engine.addEntry(details(), carNumber: 4)
        let photo = try h.writeFile("car.png", try PNGFixture.png(width: 40, height: 30))
        try await h.engine.setPhoto(id, from: photo)
        let logo = try h.writeFile("logo.png", try PNGFixture.png(width: 20, height: 20))
        try await h.engine.setLogo(from: logo)
        return id
    }

    private func assertResolves(_ snapshot: EngineSnapshot, _ id: EntryID, under store: EventStore) throws {
        let photo = try #require(snapshot.photoURLs[id])
        let logo = try #require(snapshot.event.logoURL)
        #expect(photo.path.hasPrefix(store.photosFolder.path + "/"))
        #expect(logo.path.hasPrefix(store.brandingFolder.path + "/"))
        #expect(FileManager.default.fileExists(atPath: photo.path))
        #expect(FileManager.default.fileExists(atPath: logo.path))
    }

    @Test func aBackupOpenedStorePublishesExistingPhotoAndLogoURLs() async throws {
        try await withEngine { h in
            let id = try await seed(h)
            let destination = BackupDestination(
                folder: h.scratch.appendingPathComponent("Backups", isDirectory: true))
            let report = try h.store.backup(to: destination, at: at(1_000))
            let opened = try EventStore.open(backup: report.snapshot)
            defer { try? opened.close() }
            try assertResolves(EngineSnapshot.load(from: opened), id, under: opened)
        }
    }

    @Test func aRestoredEventPublishesExistingPhotoAndLogoURLs() async throws {
        try await withEngine { h in
            let id = try await seed(h)
            let destination = BackupDestination(
                folder: h.scratch.appendingPathComponent("Backups", isDirectory: true))
            let report = try h.store.backup(to: destination, at: at(1_000))
            let target = h.scratch.appendingPathComponent("restored.derby", isDirectory: true)
            try report.snapshot.restore(to: target)
            let restored = try EventStore.open(at: target)
            defer { try? restored.close() }
            try assertResolves(EngineSnapshot.load(from: restored), id, under: restored)
        }
    }

    @Test func aBackupOpenedStoreRefusesStoredPathsOutsideItsAssetFolders() async throws {
        try await withEngine { h in
            _ = try await seed(h)
            let destination = BackupDestination(
                folder: h.scratch.appendingPathComponent("Backups", isDirectory: true))
            let report = try h.store.backup(to: destination, at: at(1_000))
            let opened = try EventStore.open(backup: report.snapshot)
            defer { try? opened.close() }
            for path in ["photos/../x.jpg", "../photos/x.jpg", "branding/x.png", "/etc/hosts", "photos/a/b.jpg"] {
                #expect(opened.photoAssetURL(path) == nil)
            }
            for path in ["branding/../x.png", "../branding/x.png", "photos/x.jpg", "/etc/hosts"] {
                #expect(opened.brandingAssetURL(path) == nil)
            }
        }
    }
}

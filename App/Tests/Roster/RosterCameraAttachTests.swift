import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RosterCameraAttachTests: XCTestCase {
    private struct Stored {
        var entry: EntryID
        var bytes: Data?
    }

    private final class Photos {
        var stored: [Stored] = []
        var failure: Error?
    }

    private struct Rejected: LocalizedError {
        var errorDescription: String? { "The disk is full." }
    }

    private func details(_ racer: String) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: LevelID(1), class: .official, bodyType: .wood)
    }

    private func roster(_ f: SettingsFixture, photos: Photos) -> RosterModel {
        RosterModel(engine: f.engine) { id, url in
            if let failure = photos.failure { throw failure }
            photos.stored.append(Stored(entry: id, bytes: try? Data(contentsOf: url)))
        }
    }

    private func sheet(_ model: RosterModel, provider: FakeCaptureProvider) -> CameraSheetModel {
        CameraSheetModel(provider: provider) { url in await model.attachFromCamera(url) }
    }

    func testAPhotoTakenInTheSheetBelongsToTheCarLoadedWhenItWasTaken() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let photos = Photos()
            let model = roster(f, photos: photos)
            let provider = FakeCaptureProvider()
            provider.captureResult = .success(Data("ann-photo".utf8))

            model.edit(first)
            let firstSheet = sheet(model, provider: provider)
            await firstSheet.open()
            await firstSheet.capture()
            XCTAssertTrue(firstSheet.isFinished)

            model.edit(second)
            provider.captureResult = .success(Data("bo-photo".utf8))
            let secondSheet = sheet(model, provider: provider)
            await secondSheet.open()
            await secondSheet.capture()
            secondSheet.close()

            XCTAssertEqual(photos.stored.map(\.entry), [first, second])
            XCTAssertEqual(photos.stored.map(\.bytes), [Data("ann-photo".utf8), Data("bo-photo".utf8)])
        }
    }

    func testAPhotoTheRosterCannotStoreKeepsTheSheetOpenWithTheReason() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let photos = Photos()
            photos.failure = Rejected()
            let model = roster(f, photos: photos)
            model.edit(id)
            let camera = sheet(model, provider: FakeCaptureProvider())
            await camera.open()
            await camera.capture()
            XCTAssertFalse(camera.isFinished)
            XCTAssertEqual(camera.message, model.message?.text)
            XCTAssertTrue(photos.stored.isEmpty)
        }
    }

    func testAPhotoTakenBeforeTheRacerIsSavedIsKeptAndStoredWithTheNewCar() async throws {
        try await withSettingsFixture { f in
            let photos = Photos()
            let model = roster(f, photos: photos)
            model.draft.carNumber = "7"
            model.draft.racerName = "Pat"
            let provider = FakeCaptureProvider()
            provider.captureResult = .success(Data("pat-photo".utf8))
            let camera = sheet(model, provider: provider)
            await camera.open()
            await camera.capture()
            XCTAssertTrue(camera.isFinished)
            XCTAssertNotNil(model.draft.pendingPhoto)

            let saved = await model.save()
            XCTAssertTrue(saved)
            let car = try XCTUnwrap(f.engine.snapshot.roster.first { $0.racerName == "Pat" })
            XCTAssertEqual(photos.stored.map(\.entry), [car.id])
            XCTAssertEqual(photos.stored.first?.bytes, Data("pat-photo".utf8))
        }
    }
}

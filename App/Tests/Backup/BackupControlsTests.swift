import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class BackupControlsTests: XCTestCase {
    private func start(_ f: SettingsFixture, folder: String?, backups: RecordingBackups) throws {
        try f.engine.updateSettings { $0.backupFolder = folder }
        f.engine.startBackups(ticker: ManualTicker()) { _, _, _ in backups }
    }

    func testBackUpNowIsBlockedWithTheReasonUntilAFolderIsSet() async throws {
        try await withSettingsFixture { f in
            let model = SettingsModel(engine: f.engine, assessBackup: { _ in [] })
            XCTAssertEqual(model.backUpNowBlocker, "Choose a backup folder first.")
            try f.engine.updateSettings { $0.backupFolder = "/Volumes/Backup" }
            XCTAssertNil(model.backUpNowBlocker)
        }
    }

    func testBackUpNowIsBlockedForAFolderInsideTheEvent() async throws {
        try await withSettingsFixture { f in
            let model = SettingsModel(engine: f.engine, assessBackup: { _ in [] })
            let inside = f.store.folder.appending(path: "backups").path
            try f.engine.updateSettings { $0.backupFolder = inside }
            XCTAssertTrue(try XCTUnwrap(model.backUpNowBlocker).contains("inside the event folder"))
        }
    }

    func testBackUpNowWritesABackupAndTheLineShowsIt() async throws {
        try await withSettingsFixture { f in
            let backups = RecordingBackups()
            try start(f, folder: "/Volumes/Backup", backups: backups)
            let model = SettingsModel(engine: f.engine, assessBackup: { _ in [] })
            model.backUpNow()
            await f.engine.waitForBackups()
            let calls = await backups.calls
            XCTAssertEqual(calls, [Timestamp(microsecondsSinceEpoch: 5_000)])
            XCTAssertEqual(model.backupLine.tone, .good)
            XCTAssertNil(model.backupNote)
        }
    }

    func testBackUpNowWithoutAFolderWritesNothingAndExplainsWhy() async throws {
        try await withSettingsFixture { f in
            let backups = RecordingBackups()
            try start(f, folder: nil, backups: backups)
            let model = SettingsModel(engine: f.engine, assessBackup: { _ in [] })
            model.backUpNow()
            await f.engine.waitForBackups()
            let calls = await backups.calls
            XCTAssertTrue(calls.isEmpty)
            XCTAssertEqual(model.backupNote, "Choose a backup folder first.")
        }
    }

    func testRaceControlShowsTheBackupLine() async throws {
        try await withSettingsFixture { f in
            let model = try f.raceModel()
            XCTAssertEqual(
                model.backupLine.text, "Backups are off. Choose a backup folder in Event Settings.")
            try start(f, folder: "/Volumes/Backup", backups: RecordingBackups())
            try f.engine.backUpNow()
            await f.engine.waitForBackups()
            XCTAssertEqual(model.backupLine.tone, .good)
        }
    }
}

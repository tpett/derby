import DerbyStore
import Foundation
import XCTest

@testable import DerbyApp

final class RestoreMessagesTests: XCTestCase {
    private func message(_ error: Error) -> RestoreMessage { RestoreMessages.message(for: error) }

    func testMissingAssetNamesTheFileAndHowToRecover() {
        let result = message(BackupError.missingAsset(path: "/Backups/assets/photos/car.jpg"))
        XCTAssertTrue(result.summary.contains("car.jpg"))
        XCTAssertTrue(result.remediation.contains("older backup"))
    }

    func testNewerSchemaSaysToUpdateTheApp() {
        let result = message(BackupError.newerSchema(Timestamp(microsecondsSinceEpoch: 1)))
        XCTAssertTrue(result.summary.contains("newer version"))
        XCTAssertTrue(result.remediation.contains("Update"))
    }

    func testCorruptSnapshotSaysToPickAnotherBackup() {
        let result = message(BackupError.corruptSnapshot(Timestamp(microsecondsSinceEpoch: 1)))
        XCTAssertTrue(result.summary.contains("damaged"))
        XCTAssertTrue(result.remediation.contains("another backup"))
    }

    func testExistingTargetSaysNothingWasRestoredAndToRename() {
        let result = message(BackupError.restoreTargetExists(URL(filePath: "/Events/A.derby")))
        XCTAssertTrue(result.summary.contains("A.derby"))
        XCTAssertTrue(result.remediation.contains("name"))
    }

    func testDiskFullSaysToFreeSpace() {
        for error in [CocoaError(.fileWriteOutOfSpace), POSIXError(.ENOSPC)] as [Error] {
            XCTAssertTrue(message(error).summary.contains("full"), "\(error)")
            XCTAssertTrue(message(error).remediation.contains("Free"), "\(error)")
        }
    }

    func testUnwritableLocationSaysToChooseAnotherFolder() {
        for error in [CocoaError(.fileWriteNoPermission), POSIXError(.EROFS), POSIXError(.EACCES)] as [Error] {
            XCTAssertTrue(message(error).summary.contains("cannot be written"), "\(error)")
            XCTAssertTrue(message(error).remediation.contains("different location"), "\(error)")
        }
    }

    func testMissingBackupFolderSaysToReconnectTheDrive() {
        for error in [CocoaError(.fileReadNoSuchFile), POSIXError(.ENOENT)] as [Error] {
            XCTAssertTrue(message(error).summary.contains("missing"), "\(error)")
            XCTAssertTrue(message(error).remediation.contains("Reconnect"), "\(error)")
        }
    }

    func testUnknownErrorsStillOfferARemediation() {
        struct Odd: Error {}
        XCTAssertFalse(message(Odd()).remediation.isEmpty)
    }

    func testTargetInsideTheBackupSaysToChooseAnotherLocation() {
        let result = message(BackupError.restoreTargetInsideBackup(URL(filePath: "/Backups/x.derby")))
        XCTAssertTrue(result.summary.contains("inside the backup folder"))
        XCTAssertTrue(result.remediation.contains("outside"))
    }

    func testUnconfirmedSyncedLocationExplainsItself() {
        XCTAssertTrue(message(EventSessionError.syncedLocationNotConfirmed).summary.contains("Confirm"))
    }

    func testUnsupportedExclusiveRenameSaysToUseAnotherDisk() {
        let result = message(BackupError.exclusiveRenameUnsupported(URL(filePath: "/Volumes/X/a.derby")))
        XCTAssertTrue(result.remediation.contains("own disk"))
    }
}

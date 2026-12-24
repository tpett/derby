import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

final class BackupStatusLineTests: XCTestCase {
    private let ready = BackupReadiness.ready(
        BackupDestination(folder: URL(fileURLWithPath: "/Volumes/Backup")))
    private let noon = Timestamp(microsecondsSinceEpoch: 12 * 3_600 * 1_000_000 + 42 * 60 * 1_000_000)

    private func line(
        _ readiness: BackupReadiness, last: Timestamp? = nil, failure: String? = nil,
        running: Bool = false
    ) -> BackupStatusLine {
        BackupStatusLine.make(
            BackupStatus(
                readiness: readiness, lastSuccess: last, failure: failure, isRunning: running),
            timeZone: TimeZone(secondsFromGMT: 0)!, locale: Locale(identifier: "en_GB"))
    }

    func testWithoutAFolderBackupsAreOffAndTheOperatorIsToldWhere() {
        let result = line(.notConfigured)
        XCTAssertEqual(result.text, "Backups are off. Choose a backup folder in Event Settings.")
        XCTAssertEqual(result.tone, .problem)
    }

    func testAFolderInsideTheEventIsExplained() {
        let result = line(.unusable(.backupInsideEvent))
        XCTAssertTrue(result.text.contains("inside the event folder"))
        XCTAssertEqual(result.tone, .problem)
    }

    func testBeforeTheFirstBackupTheLineSaysNoneYet() {
        let result = line(ready)
        XCTAssertEqual(result.text, "No backup yet. One is written after each accepted heat.")
        XCTAssertEqual(result.tone, .neutral)
    }

    func testTheLastSuccessShowsItsClockTime() {
        let result = line(ready, last: noon)
        XCTAssertEqual(result.text, "Last backup 12:42")
        XCTAssertEqual(result.tone, .good)
    }

    func testARunningBackupSaysSo() {
        XCTAssertEqual(line(ready, last: noon, running: true).text, "Backing up…")
    }

    func testAFailureNamesTheCauseAndTheLastGoodBackup() {
        let result = line(ready, last: noon, failure: "No space left on device")
        XCTAssertEqual(
            result.text, "Backup failed: No space left on device. Last good backup 12:42.")
        XCTAssertEqual(result.tone, .problem)
    }

    func testAFailureWithNoEarlierSuccessSaysNoneWasWritten() {
        XCTAssertEqual(
            line(ready, failure: "Disk is read-only").text,
            "Backup failed: Disk is read-only. No backup has been written yet.")
    }

    func testAFolderProblemOutranksAnOldFailure() {
        XCTAssertEqual(
            line(.notConfigured, failure: "old").text,
            "Backups are off. Choose a backup folder in Event Settings.")
    }
}

import DerbyStore
import XCTest

@testable import DerbyApp

final class SyncedLocationWarningTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func testEachSyncedLocationProducesItsOwnWarning() {
        let cases: [(String, SyncedLocation, String)] = [
            ("/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Derby/a.derby", .iCloudDrive, "iCloud Drive"),
            ("/Users/test/Library/CloudStorage/Dropbox/a.derby", .cloudStorage, "cloud storage"),
            ("/Users/test/Desktop/a.derby", .desktop, "Desktop"),
            ("/Users/test/Documents/Derby/a.derby", .documents, "Documents"),
        ]
        for (path, location, name) in cases {
            let warning = EventLocationWarning.check(folder: URL(filePath: path), home: home)
            XCTAssertEqual(warning?.location, location, path)
            XCTAssertTrue(warning?.message.contains(name) ?? false, path)
        }
    }

    func testApplicationSupportAndOtherFoldersHaveNoWarning() {
        for path in [
            "/Users/test/Library/Application Support/Derby/a.derby",
            "/Volumes/Race/a.derby",
            "/Users/test/Downloads/a.derby",
            "/Users/test/DocumentsBackup/a.derby",
        ] {
            XCTAssertNil(EventLocationWarning.check(folder: URL(filePath: path), home: home), path)
        }
    }

    func testMessageSaysSyncCanCorruptTheDatabaseAndUploadsChildrenData() {
        let message = EventLocationWarning(location: .documents).message
        XCTAssertTrue(message.contains("corrupt"))
        XCTAssertTrue(message.contains("names and photos"))
    }
}

import Foundation
import Testing

@testable import DerbyStore

struct BackupLocationTests {
    let home = URL(fileURLWithPath: "/Users/scout", isDirectory: true)

    func classify(_ path: String) -> SyncedLocation? {
        BackupLocation.syncedLocation(of: URL(fileURLWithPath: path), home: home)
    }

    @Test(
        arguments: [
            ("/Users/scout/Library/Mobile Documents/com~apple~CloudDocs/Derby", SyncedLocation.iCloudDrive),
            ("/Users/scout/Library/Mobile Documents", .iCloudDrive),
            ("/Users/scout/Library/CloudStorage/Dropbox/Derby", .cloudStorage),
            ("/Users/scout/Desktop", .desktop),
            ("/Users/scout/Desktop/Derby/Backups", .desktop),
            ("/Users/scout/Documents/Derby", .documents),
        ] as [(String, SyncedLocation)])
    func syncedFoldersAreClassified(path: String, expected: SyncedLocation) {
        #expect(classify(path) == expected)
    }

    @Test(arguments: [
        "/Users/scout/Library/Application Support/Derby",
        "/Users/scout/Downloads",
        "/Users/scout/DesktopBackups",
        "/Users/scout/Documents2/x",
        "/Users/other/Desktop",
        "/Volumes/Backup/Derby",
        "/Users/scout/Projects/Desktop",
        "/",
    ])
    func otherFoldersAreNotSynced(path: String) {
        #expect(classify(path) == nil)
    }

    @Test func dotDotComponentsCannotHideASyncedFolder() {
        #expect(classify("/Users/scout/Library/Application Support/../../Desktop/x") == .desktop)
    }

    @Test func destinationOnTheSameDiskAsTheEventIsFlagged() throws {
        try withTemporaryFolder { root in
            let event = root.appendingPathComponent("live.derby")
            let destination = root.appendingPathComponent("Backups/deeper")
            let assessment = try BackupLocation.assess(destination: destination, eventFolder: event, home: home)
            #expect(assessment.warnings.contains(.sameDiskAsEvent))
            #expect(assessment.sameDiskAsEvent)
        }
    }

    @Test func syncedDestinationWarnsEvenWhenTheDiskDiffers() throws {
        try withTemporaryFolder { root in
            let assessment = try BackupLocation.assess(
                destination: home.appendingPathComponent("Documents/Backups"),
                eventFolder: root.appendingPathComponent("live.derby"), home: home)
            #expect(assessment.warnings.contains(.synced(.documents)))
        }
    }

    @Test func unsyncedLocationHasNoSyncedWarning() throws {
        try withTemporaryFolder { root in
            let assessment = try BackupLocation.assess(
                destination: root.appendingPathComponent("Backups"),
                eventFolder: root.appendingPathComponent("live.derby"),
                home: home)
            #expect(assessment.synced == nil)
            #expect(!assessment.warnings.contains { if case .synced = $0 { true } else { false } })
        }
    }
}

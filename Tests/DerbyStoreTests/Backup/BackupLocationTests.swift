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

    struct FakeVolumes: VolumeInspecting {
        var volumes: [(prefix: String, info: VolumeInfo)]
        func volume(containing url: URL) throws -> VolumeInfo {
            let path = url.standardizedFileURL.path
            return try #require(volumes.first { path.hasPrefix($0.prefix) }).info
        }
    }

    static let laptop = VolumeInfo(id: "laptop", isInternal: true, isRemovable: false, isLocal: true)
    static let stick = VolumeInfo(id: "stick", isInternal: false, isRemovable: true, isLocal: true)
    static let otherInternal = VolumeInfo(id: "second", isInternal: true, isRemovable: false, isLocal: true)

    func assess(event: VolumeInfo, destination: VolumeInfo) throws -> BackupLocationAssessment {
        let volumes = FakeVolumes(volumes: [("/Volumes/E", event), ("/Volumes/D", destination)])
        return try BackupLocation.assess(
            destination: URL(fileURLWithPath: "/Volumes/D/Backups"),
            eventFolder: URL(fileURLWithPath: "/Volumes/E/live.derby"), home: home, volumes: volumes)
    }

    @Test func sameVolumeIsFlaggedSeparatelyFromTheInternalDisk() throws {
        let same = try assess(event: Self.stick, destination: Self.stick)
        #expect(same.sameDiskAsEvent && !same.destinationOnInternalDisk)
        #expect(same.warnings == [.sameDiskAsEvent])
    }

    @Test func internalDestinationWarnsEvenWhenTheEventIsOnAnExternalVolume() throws {
        let result = try assess(event: Self.stick, destination: Self.laptop)
        #expect(!result.sameDiskAsEvent)
        #expect(result.destinationOnInternalDisk)
        #expect(result.warnings == [.destinationOnInternalDisk])
    }

    @Test func eventAndDestinationOnTheLaptopRaiseBothWarnings() throws {
        let result = try assess(event: Self.laptop, destination: Self.laptop)
        #expect(result.warnings == [.sameDiskAsEvent, .destinationOnInternalDisk])
    }

    @Test func differentInternalVolumesAreNotTheSameDiskButStillInternal() throws {
        let result = try assess(event: Self.laptop, destination: Self.otherInternal)
        #expect(!result.sameDiskAsEvent)
        #expect(result.destinationOnInternalDisk)
    }

    @Test func externalDestinationOnAnotherVolumeHasNoDiskWarnings() throws {
        let result = try assess(event: Self.laptop, destination: Self.stick)
        #expect(result.warnings.isEmpty)
    }

    @Test func removableButInternalFlaggedVolumeCountsAsExternal() throws {
        let sdCard = VolumeInfo(id: "sd", isInternal: true, isRemovable: true, isLocal: true)
        #expect(try assess(event: Self.laptop, destination: sdCard).warnings.isEmpty)
    }

    @Test func systemInspectorReportsTheSameVolumeForSiblingFolders() throws {
        try withTemporaryFolder { root in
            let inspector = SystemVolumeInspector()
            let a = try inspector.volume(containing: root.appendingPathComponent("a/b"))
            let b = try inspector.volume(containing: root)
            #expect(a == b)
        }
    }

    @Test func syncedDestinationWarnsEvenWhenTheDiskDiffers() throws {
        let volumes = FakeVolumes(volumes: [("/", Self.stick)])
        let assessment = try BackupLocation.assess(
            destination: home.appendingPathComponent("Documents/Backups"),
            eventFolder: URL(fileURLWithPath: "/Volumes/E/live.derby"), home: home, volumes: volumes)
        #expect(assessment.warnings.contains(.synced(.documents)))
    }

    @Test func symlinkAliasesIntoSyncedFoldersAreClassified() throws {
        try withTemporaryFolder { root in
            let fm = FileManager.default
            let fakeHome = root.appendingPathComponent("home", isDirectory: true)
            try fm.createDirectory(at: fakeHome.appendingPathComponent("Documents"), withIntermediateDirectories: true)
            try fm.createDirectory(
                at: fakeHome.appendingPathComponent("Library/CloudStorage/Dropbox"), withIntermediateDirectories: true)
            let docs = root.appendingPathComponent("docs-alias")
            let cloud = root.appendingPathComponent("cloud-alias")
            try fm.createSymbolicLink(at: docs, withDestinationURL: fakeHome.appendingPathComponent("Documents"))
            try fm.createSymbolicLink(
                at: cloud, withDestinationURL: fakeHome.appendingPathComponent("Library/CloudStorage/Dropbox"))

            #expect(
                BackupLocation.syncedLocation(of: docs.appendingPathComponent("Backups/new"), home: fakeHome)
                    == .documents)
            #expect(BackupLocation.syncedLocation(of: cloud, home: fakeHome) == .cloudStorage)
            #expect(BackupLocation.syncedLocation(of: root.appendingPathComponent("elsewhere"), home: fakeHome) == nil)
        }
    }

    @Test func aSymlinkedHomeStillClassifiesItsFolders() throws {
        try withTemporaryFolder { root in
            let fm = FileManager.default
            let real = root.appendingPathComponent("real-home", isDirectory: true)
            try fm.createDirectory(at: real.appendingPathComponent("Desktop"), withIntermediateDirectories: true)
            let linkedHome = root.appendingPathComponent("linked-home")
            try fm.createSymbolicLink(at: linkedHome, withDestinationURL: real)
            #expect(
                BackupLocation.syncedLocation(of: real.appendingPathComponent("Desktop/x"), home: linkedHome)
                    == .desktop)
        }
    }

    @Test func destinationPathsExpandTildeAndRefuseRelativePaths() throws {
        let expanded = try BackupDestination(path: "~/Backups")
        #expect(expanded.folder.path == NSHomeDirectory() + "/Backups")
        #expect(try BackupDestination(path: "/Volumes/Stick/Derby").folder.path == "/Volumes/Stick/Derby")
        #expect(throws: BackupError.relativePath("Backups")) { try BackupDestination(path: "Backups") }
        #expect(throws: BackupError.relativePath("")) { try BackupDestination(path: "") }
    }

    @Test func assessRefusesARelativeURL() {
        #expect(throws: BackupError.self) {
            try BackupLocation.assess(
                destination: URL(string: "Backups")!, eventFolder: URL(fileURLWithPath: "/x"), home: home)
        }
    }
}

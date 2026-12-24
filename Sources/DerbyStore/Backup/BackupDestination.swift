import Foundation

public enum BackupError: Error, Equatable {
    case snapshotExists(Timestamp)
    case invalidTimestamp(Timestamp)
    case restoreTargetExists(URL)
    case relativePath(String)
    case unsafeDestination(URL)
    case invalidAssetName(String)
    case missingAsset(String)
    case assetMismatch(String)
}

public struct BackupDestination: Hashable, Sendable {
    public let folder: URL

    public var snapshotsFolder: URL { folder.appendingPathComponent("snapshots", isDirectory: true) }
    var assetsFolder: URL { folder.appendingPathComponent("assets", isDirectory: true) }
    public var photosFolder: URL {
        assetsFolder.appendingPathComponent(EventStore.photosFolderName, isDirectory: true)
    }
    public var brandingFolder: URL {
        assetsFolder.appendingPathComponent(EventStore.brandingFolderName, isDirectory: true)
    }

    public init(folder: URL) {
        self.folder = folder
    }

    /// Expands a leading `~` and refuses anything that is not then an absolute path.
    public init(path: String) throws {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw BackupError.relativePath(path) }
        self.init(folder: URL(fileURLWithPath: expanded, isDirectory: true))
    }

    /// Complete snapshots, oldest first. Only directories carrying this format's marker, a
    /// matching name and a database count; symlinks, unfinished staging and foreign entries do not.
    public func snapshots() throws -> [BackupSnapshot] {
        guard FileManager.default.fileExists(atPath: snapshotsFolder.path) else { return [] }
        try Self.requireRealDirectory(snapshotsFolder)
        let names = try FileManager.default.contentsOfDirectory(atPath: snapshotsFolder.path)
        return names.compactMap { name in
            let url = snapshotsFolder.appendingPathComponent(name, isDirectory: true)
            guard let stamp = Self.timestamp(fromSnapshotName: name),
                Self.isOwnedSnapshot(url, timestamp: stamp)
            else { return nil }
            return BackupSnapshot(timestamp: stamp, folder: url, destination: self)
        }.sorted { $0.timestamp < $1.timestamp }
    }

    func prepare() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for url in [snapshotsFolder, assetsFolder, photosFolder, brandingFolder] {
            if fm.fileExists(atPath: url.path) || Self.isSymbolicLink(url) {
                try Self.requireRealDirectory(url)
            } else {
                try fm.createDirectory(at: url, withIntermediateDirectories: false)
            }
        }
    }

    func makeStagingFolder() throws -> URL {
        try prepare()
        let url = snapshotsFolder.appendingPathComponent(
            Self.stagingPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        try Data().write(to: url.appendingPathComponent(Self.stagingMarker))
        return url
    }

    func removeStaleStagingFolders() throws {
        let fm = FileManager.default
        for name in try fm.contentsOfDirectory(atPath: snapshotsFolder.path)
        where name.hasPrefix(Self.stagingPrefix)
            && UUID(uuidString: String(name.dropFirst(Self.stagingPrefix.count))) != nil
        {
            let url = snapshotsFolder.appendingPathComponent(name, isDirectory: true)
            guard Self.isRealDirectory(url),
                fm.fileExists(atPath: url.appendingPathComponent(Self.stagingMarker).path)
            else { continue }
            try fm.removeItem(at: url)
        }
    }

    static let snapshotPrefix = "backup-"
    static let snapshotSuffix = ".derby"
    static let stagingPrefix = ".staging-"
    static let stagingMarker = "derby-staging"
    static let snapshotMarker = "derby-backup.json"
    static let formatVersion = 1

    struct SnapshotMarker: Codable, Equatable {
        var format: Int
        var timestampMicros: Int64
    }

    static func snapshotName(_ timestamp: Timestamp) -> String {
        let digits = String(timestamp.microsecondsSinceEpoch)
        return snapshotPrefix + String(repeating: "0", count: 20 - digits.count) + digits
            + snapshotSuffix
    }

    static func writeMarker(_ timestamp: Timestamp, in folder: URL) throws {
        let marker = SnapshotMarker(
            format: formatVersion, timestampMicros: timestamp.microsecondsSinceEpoch)
        try JSONEncoder().encode(marker).write(to: folder.appendingPathComponent(snapshotMarker))
    }

    static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    static func isRealDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        else { return false }
        return values.isSymbolicLink != true && values.isDirectory == true
    }

    static func isRegularFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        else { return false }
        return values.isSymbolicLink != true && values.isRegularFile == true
    }

    static func requireRealDirectory(_ url: URL) throws {
        guard isRealDirectory(url) else { throw BackupError.unsafeDestination(url) }
    }

    private static func isOwnedSnapshot(_ url: URL, timestamp: Timestamp) -> Bool {
        guard isRealDirectory(url), isRegularFile(url.appendingPathComponent(EventStore.databaseFileName)),
            let data = try? Data(contentsOf: url.appendingPathComponent(snapshotMarker)),
            let marker = try? JSONDecoder().decode(SnapshotMarker.self, from: data)
        else { return false }
        return marker
            == SnapshotMarker(
                format: formatVersion, timestampMicros: timestamp.microsecondsSinceEpoch)
    }

    private static func timestamp(fromSnapshotName name: String) -> Timestamp? {
        guard name.hasPrefix(snapshotPrefix), name.hasSuffix(snapshotSuffix) else { return nil }
        let digits = name.dropFirst(snapshotPrefix.count).dropLast(snapshotSuffix.count)
        guard digits.count == 20, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
            let micros = Int64(digits)
        else { return nil }
        return Timestamp(microsecondsSinceEpoch: micros)
    }
}

public struct BackupSnapshot: Hashable, Sendable {
    public let timestamp: Timestamp
    public let folder: URL
    public let destination: BackupDestination

    /// Rebuilds a full event folder: the snapshot database plus every photo and branding asset
    /// held by the destination, so recovery needs nothing from the source laptop.
    public func restore(to target: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else {
            throw BackupError.restoreTargetExists(target)
        }
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".restoring-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            try fm.copyItem(
                at: folder.appendingPathComponent(EventStore.databaseFileName),
                to: staging.appendingPathComponent(EventStore.databaseFileName))
            try fm.copyAllFiles(
                from: destination.photosFolder,
                to: staging.appendingPathComponent(EventStore.photosFolderName, isDirectory: true))
            try fm.copyAllFiles(
                from: destination.brandingFolder,
                to: staging.appendingPathComponent(EventStore.brandingFolderName, isDirectory: true))
            try fm.moveItem(at: staging, to: target)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }
}

public struct BackupReport: Hashable, Sendable {
    public let snapshot: BackupSnapshot
    public let pruned: [Timestamp]
}

extension FileManager {
    fileprivate func copyAllFiles(from source: URL, to target: URL) throws {
        try createDirectory(at: target, withIntermediateDirectories: true)
        for name in try contentsOfDirectory(atPath: source.path) {
            let entry = source.appendingPathComponent(name)
            guard BackupDestination.isRegularFile(entry), !name.hasPrefix(".") else { continue }
            try copyItem(at: entry, to: target.appendingPathComponent(name))
        }
    }

    /// Copies one immutable asset into `target` unless it is already there; a same-named file of a
    /// different size is a conflict. The copy lands under a temporary name and is size-checked
    /// before it takes its final name.
    func copyImmutableAsset(named name: String, from source: URL, to target: URL) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
            throw BackupError.invalidAssetName(name)
        }
        let origin = source.appendingPathComponent(name)
        guard BackupDestination.isRegularFile(origin),
            let size = try origin.resourceValues(forKeys: [.fileSizeKey]).fileSize
        else { throw BackupError.missingAsset(name) }

        let final = target.appendingPathComponent(name)
        if fileExists(atPath: final.path) || BackupDestination.isSymbolicLink(final) {
            guard BackupDestination.isRegularFile(final),
                try final.resourceValues(forKeys: [.fileSizeKey]).fileSize == size
            else { throw BackupError.assetMismatch(name) }
            return
        }
        let temporary = target.appendingPathComponent(".copying-\(UUID().uuidString)")
        do {
            try copyItem(at: origin, to: temporary)
            guard try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize == size else {
                throw BackupError.assetMismatch(name)
            }
            try moveItem(at: temporary, to: final)
        } catch {
            try? removeItem(at: temporary)
            throw error
        }
    }
}

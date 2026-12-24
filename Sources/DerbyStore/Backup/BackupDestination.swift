import Foundation
import GRDB

public enum BackupError: Error, Equatable {
    case snapshotExists(Timestamp)
    case invalidTimestamp(Timestamp)
    case restoreTargetExists(URL)
    case relativePath(String)
    case unsafeDestination(URL)
    case invalidAssetName(String)
    case missingAsset(path: String)
    case assetMismatch(String)
    case destinationBusy(URL)
    case newerSchema(Timestamp)
    case corruptSnapshot(Timestamp)
    case restoreTargetInsideBackup(URL)
    case exclusiveRenameUnsupported(URL)
}

extension BackupError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .snapshotExists: "A backup with that timestamp already exists."
        case .invalidTimestamp: "The backup time is not valid."
        case .restoreTargetExists(let url): "\(url.path) already exists, so nothing was restored."
        case .relativePath(let path): "\"\(path)\" is not an absolute folder path."
        case .unsafeDestination(let url):
            "The backup folder \(url.path) is a link or not a folder, so it was not used."
        case .invalidAssetName(let name): "\"\(name)\" is not a valid photo or logo file name."
        case .missingAsset(let path):
            "The file \(path) is missing and has never been backed up."
        case .assetMismatch(let name):
            "The backed-up copy of \(name) differs from the original, so it was not overwritten."
        case .destinationBusy(let url): "Another backup to \(url.path) is already running."
        case .newerSchema: "This backup was made by a newer version of Derby."
        case .corruptSnapshot: "This backup's database cannot be read."
        case .exclusiveRenameUnsupported(let url):
            "\(url.deletingLastPathComponent().path) cannot safely receive a restored event,"
                + " so nothing was restored."
        case .restoreTargetInsideBackup(let url):
            "\(url.path) is inside the backup folder, so nothing was restored."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .missingAsset:
            "Put the file back in the event folder, or remove its photo record, then back up again."
        case .destinationBusy: "Wait for the other backup to finish and try again."
        case .newerSchema: "Update Derby, or restore an older backup."
        case .corruptSnapshot: "Restore a different backup; this one is damaged."
        case .restoreTargetInsideBackup: "Choose a location outside the backup folder."
        case .exclusiveRenameUnsupported:
            "Restore to a location on a disk that supports safe renames, such as the Mac's own disk."
        default: nil
        }
    }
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

    /// True when `url` is the backup folder or anything under it, through symlinks.
    public func contains(_ url: URL) -> Bool {
        let root = BackupLocation.canonical(folder).pathComponents.map { $0.lowercased() }
        let candidate = BackupLocation.canonical(url).pathComponents.map { $0.lowercased() }
        return candidate.starts(with: root)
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

    func withLock<T>(wait: Bool, _ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(Self.lockFileName).path
        let descriptor = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        if flock(descriptor, wait ? LOCK_EX : LOCK_EX | LOCK_NB) != 0 {
            if errno == EWOULDBLOCK { throw BackupError.destinationBusy(folder) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return try body()
    }

    func removeStaleStagingFolders(createdBefore start: Date) throws {
        let fm = FileManager.default
        for name in try fm.contentsOfDirectory(atPath: snapshotsFolder.path)
        where name.hasPrefix(Self.stagingPrefix)
            && UUID(uuidString: String(name.dropFirst(Self.stagingPrefix.count))) != nil
        {
            let url = snapshotsFolder.appendingPathComponent(name, isDirectory: true)
            guard Self.isRealDirectory(url),
                let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
                created <= start,
                fm.fileExists(atPath: url.appendingPathComponent(Self.stagingMarker).path)
            else { continue }
            try fm.removeItem(at: url)
        }
    }

    static let lockFileName = ".derby-backup.lock"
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

    public init(timestamp: Timestamp, folder: URL, destination: BackupDestination) {
        self.timestamp = timestamp
        self.folder = folder
        self.destination = destination
    }

    /// Rebuilds a full event folder from the snapshot and exactly the assets it references,
    /// never writing into the backup. Fails closed rather than publish without an exclusive
    /// rename; cancelling the calling task stops it before publication.
    public func restore(to target: URL) throws {
        try restore(to: target, hooks: RestoreHooks())
    }

    func restore(to target: URL, hooks: RestoreHooks) throws {
        let fm = FileManager.default
        try Task.checkCancellation()
        guard !destination.contains(target) else {
            throw BackupError.restoreTargetInsideBackup(target)
        }
        guard !fm.fileExists(atPath: target.path) else {
            throw BackupError.restoreTargetExists(target)
        }
        try requireRestorableDatabase()
        let references = try BackupAssets.references(inSnapshotAt: databaseFile)
        let photos = try references.photos.map {
            try BackupAssets.validatedSource(named: $0, in: destination.photosFolder)
        }
        let branding = try references.branding.map {
            try BackupAssets.validatedSource(named: $0, in: destination.brandingFolder)
        }
        try Task.checkCancellation()

        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".restoring-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            try fm.copyItem(
                at: databaseFile, to: staging.appendingPathComponent(EventStore.databaseFileName))
            try hooks.afterDatabaseCopied(staging)
            try Task.checkCancellation()
            for (folderName, files) in [
                (EventStore.photosFolderName, photos), (EventStore.brandingFolderName, branding),
            ] {
                let folder = staging.appendingPathComponent(folderName, isDirectory: true)
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                for file in files {
                    try fm.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
                    try Task.checkCancellation()
                }
            }
            try hooks.beforePublish(staging)
            try Task.checkCancellation()
            try Self.publish(staging, as: target, hooks: hooks)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    private static func publish(_ staging: URL, as target: URL, hooks: RestoreHooks) throws {
        if hooks.exclusiveRename(staging.path, target.path) == 0 { return }
        switch errno {
        case EEXIST: throw BackupError.restoreTargetExists(target)
        case ENOTSUP, EINVAL: throw BackupError.exclusiveRenameUnsupported(target)
        default: throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

struct RestoreHooks {
    var afterDatabaseCopied: (URL) throws -> Void = { _ in }
    var beforePublish: (URL) throws -> Void = { _ in }
    var exclusiveRename: (String, String) -> Int32 = { renamex_np($0, $1, UInt32(RENAME_EXCL)) }
}

public struct BackupReport: Hashable, Sendable {
    public let snapshot: BackupSnapshot
    public let pruned: [Timestamp]

    public init(snapshot: BackupSnapshot, pruned: [Timestamp]) {
        self.snapshot = snapshot
        self.pruned = pruned
    }
}

enum BackupAssets {
    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    static func validName(_ name: String) throws {
        guard isValidName(name) else { throw BackupError.invalidAssetName(name) }
    }

    static func validatedSource(named name: String, in folder: URL) throws -> URL {
        try validName(name)
        let url = folder.appendingPathComponent(name)
        guard BackupDestination.isRegularFile(url) else { throw BackupError.missingAsset(path: url.path) }
        return url
    }

    /// The file name inside `folder` for a stored event-relative path such as `photos/x.jpg`.
    static func assetName(forStoredPath path: String, in folder: String) throws -> String {
        let name = path.hasPrefix(folder + "/") ? String(path.dropFirst(folder.count + 1)) : path
        try validName(name)
        return name
    }

    /// Asset file names, not stored paths: every folder holds its files flat.
    static func references(inSnapshotAt file: URL) throws -> (photos: [String], branding: [String]) {
        let (photos, branding) = try SnapshotDatabase.read(file) { database in
            (
                try database.firstColumn(
                    """
                    SELECT original_file FROM photo
                    UNION SELECT crop_file FROM photo WHERE crop_file IS NOT NULL
                    ORDER BY 1
                    """
                ).compactMap { $0 },
                try database.firstColumn("SELECT logo_file FROM event WHERE logo_file IS NOT NULL")
                    .compactMap { $0 }
            )
        }
        return (
            try photos.map { try assetName(forStoredPath: $0, in: EventStore.photosFolderName) },
            try branding.map { try assetName(forStoredPath: $0, in: EventStore.brandingFolderName) }
        )
    }
}

extension FileManager {
    /// Copies one immutable asset into `target` unless a valid copy is already there. The source
    /// is needed only when copying; a same-named destination file of another size is a conflict.
    /// The copy lands under a temporary name and is size-checked before it takes its final name.
    func copyImmutableAsset(named name: String, from source: URL, to target: URL) throws {
        try BackupAssets.validName(name)
        let origin = source.appendingPathComponent(name)
        let sourceSize =
            BackupDestination.isRegularFile(origin)
            ? try origin.resourceValues(forKeys: [.fileSizeKey]).fileSize : nil

        let final = target.appendingPathComponent(name)
        if fileExists(atPath: final.path) || BackupDestination.isSymbolicLink(final) {
            guard BackupDestination.isRegularFile(final),
                let existing = try final.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                sourceSize == nil || sourceSize == existing
            else { throw BackupError.assetMismatch(name) }
            return
        }
        guard let size = sourceSize else { throw BackupError.missingAsset(path: origin.path) }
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

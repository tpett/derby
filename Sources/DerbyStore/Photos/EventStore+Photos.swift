import Foundation
import GRDB

public struct PhotoCleanupIssue: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case outsidePhotosFolder
        case removalFailed(String)
    }

    public var path: String
    public var reason: Reason
}

/// A committed save. `cleanupIssues` lists superseded assets that could not be removed.
public struct SavedPhoto: Equatable, Sendable {
    public var record: PhotoRecord
    public var cleanupIssues: [PhotoCleanupIssue]
}

struct PhotoFileOperations: Sendable {
    var write: @Sendable (Data, URL) throws -> Void
    var remove: @Sendable (URL) throws -> Void
    var newToken: @Sendable () -> String
    var beforeCommit: @Sendable () throws -> Void

    static let live = PhotoFileOperations(
        write: { try $0.write(to: $1, options: .atomic) },
        remove: { try FileManager.default.removeItem(at: $0) },
        newToken: { UUID().uuidString.lowercased() },
        beforeCommit: {})
}

extension EventStore {
    /// Keeps the source bytes as the original, writes the upright 4:3 crop, and saves the entry's
    /// single Photo row, replacing any earlier photo for that entry. Assets get fresh names and are
    /// never overwritten; the superseded ones are removed only after the row commits.
    @discardableResult
    public func savePhoto(
        entryID: Int64, imageData: Data, takenAt: Timestamp? = nil
    ) throws -> SavedPhoto {
        try savePhoto(
            entryID: entryID, imageData: imageData, takenAt: takenAt, operations: .live)
    }

    func savePhoto(
        entryID: Int64, imageData: Data, takenAt: Timestamp? = nil, operations: PhotoFileOperations
    ) throws -> SavedPhoto {
        let processed = try PhotoCrop.process(imageData)
        let stem = "\(Self.photosFolderName)/\(entryID)-\(operations.newToken())"
        let originalFile = "\(stem)-original.\(processed.originalExtension)"
        let cropFile = "\(stem)-4x3.jpg"
        let newURLs = [originalFile, cropFile].map { folder.appendingPathComponent($0) }

        let record: PhotoRecord
        let previous: [String]
        do {
            (record, previous) = try database.write { db in
                guard try EntryRecord.fetchOne(db, key: entryID) != nil else {
                    throw PhotoError.entryNotFound(entryID)
                }
                try operations.write(imageData, newURLs[0])
                try operations.write(processed.cropJPEG, newURLs[1])

                let existing = try PhotoRecord.filter(Column("entry_id") == entryID).fetchOne(db)
                var row = existing ?? PhotoRecord(entryID: entryID, originalFile: originalFile)
                row.originalFile = originalFile
                row.cropFile = cropFile
                row.takenAt = takenAt
                if existing == nil { try row.insert(db) } else { try row.update(db) }
                try operations.beforeCommit()
                return (row, [existing?.originalFile, existing?.cropFile].compactMap { $0 })
            }
        } catch {
            for url in newURLs { try? FileManager.default.removeItem(at: url) }
            throw error
        }

        return SavedPhoto(
            record: record, cleanupIssues: removeSuperseded(previous, operations: operations))
    }

    func removeSuperseded(
        _ paths: [String], operations: PhotoFileOperations
    ) -> [PhotoCleanupIssue] {
        var issues: [PhotoCleanupIssue] = []
        for path in paths {
            guard let url = photoAssetURL(path) else {
                issues.append(PhotoCleanupIssue(path: path, reason: .outsidePhotosFolder))
                continue
            }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try operations.remove(url)
            } catch {
                issues.append(
                    PhotoCleanupIssue(
                        path: path, reason: .removalFailed(String(describing: error))))
            }
        }
        return issues
    }

    /// Nil when the stored path does not resolve inside the photos folder.
    public func photoAssetURL(_ path: String) -> URL? {
        assetURL(forStoredPath: path, folderName: Self.photosFolderName, in: photosFolder)
    }

    /// Nil when the stored path does not resolve inside the branding folder.
    public func brandingAssetURL(_ path: String) -> URL? {
        assetURL(forStoredPath: path, folderName: Self.brandingFolderName, in: brandingFolder)
    }

    /// Stored paths are `<folderName>/<file>`; `folder` is where the files live, which in an
    /// opened backup is a flat asset folder rather than a subfolder of the event folder.
    private func assetURL(forStoredPath path: String, folderName: String, in folder: URL) -> URL? {
        let prefix = folderName + "/"
        guard path.hasPrefix(prefix) else { return nil }
        let name = String(path.dropFirst(prefix.count))
        guard BackupAssets.isValidName(name) else { return nil }
        let url = folder.appendingPathComponent(name)
        let root = folder.resolvingSymlinksInPath().path
        return url.resolvingSymlinksInPath().path.hasPrefix(root + "/") ? url : nil
    }
}

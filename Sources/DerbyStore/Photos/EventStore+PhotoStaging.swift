import Foundation
import GRDB

/// Photo files written to the event folder that no Photo row refers to yet.
public struct StagedPhoto: Equatable, Sendable {
    public let entryID: Int64
    public let originalFile: String
    public let cropFile: String
}

extension EventStore {
    /// Processes the image and writes both asset files under fresh names, without touching the
    /// database. Publish the result in a transaction with `AuditTransaction.publish`, or
    /// `discard` it.
    public func stagePhoto(entryID: Int64, imageData: Data) throws -> StagedPhoto {
        let processed = try PhotoCrop.process(imageData)
        let stem = "\(Self.photosFolderName)/\(entryID)-\(UUID().uuidString.lowercased())"
        let staged = StagedPhoto(
            entryID: entryID, originalFile: "\(stem)-original.\(processed.originalExtension)",
            cropFile: "\(stem)-4x3.jpg")
        do {
            try imageData.write(
                to: folder.appendingPathComponent(staged.originalFile), options: .atomic)
            try processed.cropJPEG.write(
                to: folder.appendingPathComponent(staged.cropFile), options: .atomic)
        } catch {
            discard(staged)
            throw error
        }
        return staged
    }

    public func discard(_ staged: StagedPhoto) {
        for path in [staged.originalFile, staged.cropFile] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(path))
        }
    }

    /// Removes assets a committed photo replaced; run only after the replacing row committed.
    public func removeSupersededPhotoAssets(_ paths: [String]) -> [PhotoCleanupIssue] {
        removeSuperseded(paths, operations: .live)
    }
}

extension AuditTransaction {
    /// Inserts or updates the entry's single Photo row with audit rows, and returns the asset
    /// paths it replaced.
    public func publish(_ staged: StagedPhoto) throws -> [String] {
        guard try entryRecord(id: staged.entryID) != nil else {
            throw PhotoError.entryNotFound(staged.entryID)
        }
        let existing = try fetchOne(PhotoRecord.filter(Column("entry_id") == staged.entryID))
        guard var row = existing else {
            var fresh = PhotoRecord(
                entryID: staged.entryID, originalFile: staged.originalFile,
                cropFile: staged.cropFile)
            try insert(&fresh)
            return []
        }
        let changes = [
            FieldChange(field: "original_file", old: row.originalFile, new: staged.originalFile),
            FieldChange(field: "crop_file", old: row.cropFile, new: staged.cropFile),
        ]
        let superseded = [row.originalFile, row.cropFile].compactMap { $0 }
        row.originalFile = staged.originalFile
        row.cropFile = staged.cropFile
        try update(row, changes: changes, reason: nil)
        return superseded
    }
}

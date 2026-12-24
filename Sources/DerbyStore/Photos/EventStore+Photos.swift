import Foundation
import GRDB

extension EventStore {
    /// Keeps the source bytes as the original, writes the upright 4:3 crop, and saves the entry's
    /// single Photo row, replacing any earlier photo for that entry.
    @discardableResult
    public func savePhoto(
        entryID: Int64, imageData: Data, takenAt: Timestamp? = nil
    ) throws -> PhotoRecord {
        let processed = try PhotoCrop.process(imageData)
        let originalFile = "\(Self.photosFolderName)/\(entryID)-original.\(processed.originalExtension)"
        let cropFile = "\(Self.photosFolderName)/\(entryID)-4x3.jpg"

        let (saved, previousOriginal) = try database.write { db -> (PhotoRecord, String?) in
            guard try EntryRecord.fetchOne(db, key: entryID) != nil else {
                throw PhotoError.entryNotFound(entryID)
            }
            try imageData.write(to: folder.appendingPathComponent(originalFile), options: .atomic)
            try processed.cropJPEG.write(to: folder.appendingPathComponent(cropFile), options: .atomic)

            let existing = try PhotoRecord.filter(Column("entry_id") == entryID).fetchOne(db)
            var record = existing ?? PhotoRecord(entryID: entryID, originalFile: originalFile)
            record.originalFile = originalFile
            record.cropFile = cropFile
            record.takenAt = takenAt
            if existing == nil { try record.insert(db) } else { try record.update(db) }
            return (record, existing?.originalFile)
        }

        if let previousOriginal, previousOriginal != originalFile {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(previousOriginal))
        }
        return saved
    }
}

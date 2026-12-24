import DerbyCore
import DerbyStore
import Foundation

extension RaceEngine {
    public nonisolated static let maxPhotoBytes = 50_000_000

    /// Reads, decodes, crops and stores the photo off the main actor; the car's single photo is
    /// replaced only once the new one is saved. Returns assets of the old photo that could not
    /// be removed.
    @discardableResult
    public func setPhoto(_ id: EntryID, from source: URL) async throws -> [PhotoCleanupIssue] {
        try Task.checkCancellation()
        let saved = try await Self.storePhoto(id, from: source, in: store)
        try reload()
        return saved.cleanupIssues
    }

    private nonisolated static func storePhoto(
        _ id: EntryID, from source: URL, in store: EventStore
    ) async throws -> SavedPhoto {
        let data: Data
        do {
            let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let bytes = values.fileSize else {
                throw EngineError.photoUnreadable
            }
            guard bytes <= maxPhotoBytes else { throw EngineError.photoTooLarge }
            data = try Data(contentsOf: source)
        } catch let error as EngineError {
            throw error
        } catch {
            throw EngineError.photoUnreadable
        }
        try Task.checkCancellation()
        do {
            return try store.savePhoto(entryID: id.rawValue, imageData: data)
        } catch let error as PhotoError {
            switch error {
            case .unreadableImage, .encodingFailed: throw EngineError.photoUnreadable
            case .imageTooSmall: throw EngineError.photoTooSmall
            case .imageTooLarge: throw EngineError.photoTooLarge
            case .entryNotFound: throw EngineError.entryNotFound(id)
            }
        }
    }
}

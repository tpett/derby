import DerbyCore
import DerbyStore
import Foundation

struct PhotoHooks: Sendable {
    var afterStaging: @Sendable () async -> Void
    var beforeCommit: @Sendable () throws -> Void

    static let live = PhotoHooks(afterStaging: {}, beforeCommit: {})
}

extension RaceEngine {
    public nonisolated static let maxPhotoBytes = 50_000_000

    /// Reads, decodes, crops and stages the photo files off the main actor, then publishes the
    /// car's single Photo row in one audited transaction. Superseded files are removed after the
    /// commit; staged files are removed if it does not happen. Returns assets that could not be
    /// removed.
    @discardableResult
    public func setPhoto(_ id: EntryID, from source: URL) async throws -> [PhotoCleanupIssue] {
        try Task.checkCancellation()
        let staged = try await Self.stagePhoto(id, from: source, in: store)
        let hooks = photoHooks
        let superseded: [String]
        do {
            await hooks.afterStaging()
            try Task.checkCancellation()
            superseded = try store.perform("set-photo", at: clock()) { tx in
                let replaced = try tx.publish(staged)
                try hooks.beforeCommit()
                return replaced
            }
        } catch let error as PhotoError {
            store.discard(staged)
            throw Self.engineError(for: error, id: id)
        } catch {
            store.discard(staged)
            throw error
        }
        let issues = store.removeSupersededPhotoAssets(superseded)
        try reload()
        return issues
    }

    private nonisolated static func stagePhoto(
        _ id: EntryID, from source: URL, in store: EventStore
    ) async throws -> StagedPhoto {
        let data: Data
        do {
            let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let bytes = values.fileSize else {
                throw EngineError.photoUnreadable
            }
            guard bytes <= maxPhotoBytes else { throw EngineError.photoFileTooLarge(bytes: bytes) }
            data = try Data(contentsOf: source)
        } catch let error as EngineError {
            throw error
        } catch {
            throw EngineError.photoUnreadable
        }
        guard data.count <= maxPhotoBytes else {
            throw EngineError.photoFileTooLarge(bytes: data.count)
        }
        try Task.checkCancellation()
        do {
            return try store.stagePhoto(entryID: id.rawValue, imageData: data)
        } catch let error as PhotoError {
            throw engineError(for: error, id: id)
        }
    }

    private nonisolated static func engineError(for error: PhotoError, id: EntryID)
        -> EngineError
    {
        switch error {
        case .unreadableImage, .encodingFailed: .photoUnreadable
        case .imageTooSmall: .photoTooSmall
        case .imageTooLarge: .photoTooManyPixels
        case .entryNotFound: .entryNotFound(id)
        }
    }
}

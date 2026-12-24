import DerbyStore
import Foundation

public struct LogoCleanupIssue: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case outsideBranding
        case removalFailed(String)
    }

    public var path: String
    public var reason: Reason
}

/// A committed logo change. `cleanupIssues` lists superseded files that could not be removed.
public struct LogoUpdate: Equatable, Sendable {
    public var cleanupIssues: [LogoCleanupIssue]
}

struct LogoFileOperations: Sendable {
    var remove: @Sendable (URL) throws -> Void
    var beforeCommit: @Sendable () throws -> Void

    static let live = LogoFileOperations(
        remove: { try FileManager.default.removeItem(at: $0) }, beforeCommit: {})
}

private struct StagedLogo: Sendable {
    var relativePath: String
    var url: URL
    var bytes: Int
}

extension RaceEngine {
    public nonisolated static let maxTitleLength = 40
    public nonisolated static let maxTroopLineLength = 40

    /// A cleared title returns to `defaultTitle`.
    public func setTitle(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? Self.defaultTitle : trimmed
        guard title.count <= Self.maxTitleLength else {
            throw EngineError.titleTooLong(length: title.count)
        }
        try execute("set-title") { tx in
            let event = try tx.eventRecord()
            guard event.title != title else { return }
            var updated = event
            updated.title = title
            try tx.update(
                updated, changes: [FieldChange(field: "title", old: event.title, new: title)],
                reason: nil)
        }
    }

    /// An empty line is stored as no line, which hides it.
    public func setTroopLine(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= Self.maxTroopLineLength else {
            throw EngineError.troopLineTooLong(length: trimmed.count)
        }
        let line = trimmed.isEmpty ? nil : trimmed
        try execute("set-troop-line") { tx in
            let event = try tx.eventRecord()
            guard event.troopLine != line else { return }
            var updated = event
            updated.troopLine = line
            try tx.update(
                updated,
                changes: [FieldChange(field: "troop_line", old: event.troopLine, new: line)],
                reason: nil)
        }
    }

    /// Reads, decodes and copies the PNG into `branding/` off the main actor, then commits the
    /// row. The superseded file is removed after the commit.
    @discardableResult
    public func setLogo(from source: URL) async throws -> LogoUpdate {
        try Task.checkCancellation()
        let staged = try await Self.stageLogo(from: source, in: store)
        let operations = logoFiles
        let previous: String?
        do {
            try Task.checkCancellation()
            previous = try store.perform("set-logo", at: clock()) { tx in
                let attributes = try? FileManager.default.attributesOfItem(atPath: staged.url.path)
                guard (attributes?[.size] as? Int) == staged.bytes else {
                    throw EngineError.logoUnreadable
                }
                let event = try tx.eventRecord()
                var updated = event
                updated.logoFile = staged.relativePath
                try tx.update(
                    updated,
                    changes: [
                        FieldChange(
                            field: "logo_file", old: event.logoFile, new: staged.relativePath)
                    ],
                    reason: nil)
                try operations.beforeCommit()
                return event.logoFile
            }
        } catch {
            try? FileManager.default.removeItem(at: staged.url)
            throw error
        }
        let issues = discardLogoFile(previous)
        try reload()
        return LogoUpdate(cleanupIssues: issues)
    }

    @discardableResult
    public func removeLogo() throws -> LogoUpdate {
        let previous = try store.perform("remove-logo", at: clock()) { tx -> String? in
            let event = try tx.eventRecord()
            guard let old = event.logoFile else { return nil }
            var updated = event
            updated.logoFile = nil
            try tx.update(
                updated, changes: [FieldChange(field: "logo_file", old: old, new: nil)],
                reason: nil)
            return old
        }
        let issues = discardLogoFile(previous)
        try reload()
        return LogoUpdate(cleanupIssues: issues)
    }

    private nonisolated static func stageLogo(from source: URL, in store: EventStore) async throws
        -> StagedLogo
    {
        let size: Int
        do {
            let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let bytes = values.fileSize else {
                throw EngineError.logoUnreadable
            }
            size = bytes
        } catch {
            throw EngineError.logoUnreadable
        }
        guard size <= LogoValidation.maxBytes else { throw EngineError.logoTooLarge(bytes: size) }
        guard let data = try? Data(contentsOf: source) else { throw EngineError.logoUnreadable }
        try LogoValidation.validate(data)

        let relative =
            "\(EventStore.brandingFolderName)/logo-\(UUID().uuidString.lowercased()).png"
        let url = store.folder.appendingPathComponent(relative)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw EngineError.logoUnreadable
        }
        return StagedLogo(relativePath: relative, url: url, bytes: data.count)
    }

    private func discardLogoFile(_ stored: String?) -> [LogoCleanupIssue] {
        guard let stored else { return [] }
        guard let url = store.brandingURL(forStoredPath: stored) else {
            return [LogoCleanupIssue(path: stored, reason: .outsideBranding)]
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            try logoFiles.remove(url)
            return []
        } catch {
            return [
                LogoCleanupIssue(path: stored, reason: .removalFailed(String(describing: error)))
            ]
        }
    }
}

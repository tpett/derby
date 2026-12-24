import DerbyStore
import Foundation
import GRDB

extension RaceEngine {
    public nonisolated static let maxTitleLength = 40
    public nonisolated static let maxTroopLineLength = 40
    public nonisolated static let maxLogoBytes = 10 * 1024 * 1024

    /// A cleared title returns to `defaultTitle`.
    public func setTitle(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? Self.defaultTitle : trimmed
        guard title.count <= Self.maxTitleLength else {
            throw EngineError.titleTooLong(length: title.count)
        }
        try execute("set-title") { tx in
            let event = try Self.event(tx, in: self.store)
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
            let event = try Self.event(tx, in: self.store)
            guard event.troopLine != line else { return }
            var updated = event
            updated.troopLine = line
            try tx.update(
                updated,
                changes: [FieldChange(field: "troop_line", old: event.troopLine, new: line)],
                reason: nil)
        }
    }

    /// Copies the PNG into `branding/` under a new name; the previous logo file is removed after
    /// the row commits.
    public func setLogo(from source: URL) throws {
        let data = try Self.readLogo(at: source)
        let relative = "\(EventStore.brandingFolderName)/logo-\(UUID().uuidString.lowercased()).png"
        let destination = store.folder.appendingPathComponent(relative)
        let previous: String?
        do {
            previous = try store.perform("set-logo", at: clock()) { tx in
                let event = try Self.event(tx, in: self.store)
                try data.write(to: destination, options: .atomic)
                var updated = event
                updated.logoFile = relative
                try tx.update(
                    updated,
                    changes: [FieldChange(field: "logo_file", old: event.logoFile, new: relative)],
                    reason: nil)
                return event.logoFile
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        discardLogoFile(previous)
        try reload()
    }

    public func removeLogo() throws {
        let previous = try store.perform("remove-logo", at: clock()) { tx -> String? in
            let event = try Self.event(tx, in: self.store)
            guard let old = event.logoFile else { return nil }
            var updated = event
            updated.logoFile = nil
            try tx.update(
                updated, changes: [FieldChange(field: "logo_file", old: old, new: nil)],
                reason: nil)
            return old
        }
        discardLogoFile(previous)
        try reload()
    }

    private nonisolated static func event(_ tx: AuditTransaction, in store: EventStore) throws -> EventRecord {
        guard let event = try tx.fetchOne(EventRecord.all()) else {
            throw EventStoreError.notAnEvent(store.folder)
        }
        return event
    }

    private nonisolated static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    private nonisolated static func readLogo(at url: URL) throws -> Data {
        let size: Int
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let bytes = values.fileSize else {
                throw EngineError.logoUnreadable
            }
            size = bytes
        } catch {
            throw EngineError.logoUnreadable
        }
        guard size <= maxLogoBytes else { throw EngineError.logoTooLarge(bytes: size) }
        guard let data = try? Data(contentsOf: url) else { throw EngineError.logoUnreadable }
        guard data.count <= maxLogoBytes else { throw EngineError.logoTooLarge(bytes: data.count) }
        let header = Array(data.prefix(16))
        guard header.count == 16, header.starts(with: pngSignature),
            Array(header[12..<16]) == Array("IHDR".utf8)
        else { throw EngineError.logoNotPNG }
        return data
    }

    private func discardLogoFile(_ stored: String?) {
        guard let stored, let url = store.brandingURL(forStoredPath: stored) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

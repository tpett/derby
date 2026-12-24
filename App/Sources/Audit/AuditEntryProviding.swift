import DerbyStore
import Foundation

protocol AuditEntryProviding: Sendable {
    func auditEntries() async throws -> [AuditEntryRecord]
}

final class InMemoryAuditProvider: AuditEntryProviding, @unchecked Sendable {
    struct Failure: Error {}

    private let lock = NSLock()
    private var entries: [AuditEntryRecord]
    private var failing = false

    init(entries: [AuditEntryRecord]) {
        self.entries = entries
    }

    func append(_ entry: AuditEntryRecord) {
        lock.withLock { entries.append(entry) }
    }

    func setFailing(_ value: Bool) {
        lock.withLock { failing = value }
    }

    func auditEntries() async throws -> [AuditEntryRecord] {
        try lock.withLock {
            if failing { throw Failure() }
            return entries
        }
    }
}

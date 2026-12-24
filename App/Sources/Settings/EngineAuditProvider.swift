import DerbyStore

struct EngineAuditProvider: AuditEntryProviding {
    let store: EventStore

    func auditEntries() async throws -> [AuditEntryRecord] {
        try store.auditEntries()
    }
}

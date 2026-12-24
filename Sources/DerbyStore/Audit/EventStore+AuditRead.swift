import GRDB

extension EventStore {
    public func auditEntries() throws -> [AuditEntryRecord] {
        try database.read { try AuditEntryRecord.order(Column("id")).fetchAll($0) }
    }
}

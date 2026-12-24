import GRDB

extension EventStore {
    /// Every audit row, oldest first.
    public func auditEntries() throws -> [AuditEntryRecord] {
        try database.read { try AuditEntryRecord.order(Column("id")).fetchAll($0) }
    }
}

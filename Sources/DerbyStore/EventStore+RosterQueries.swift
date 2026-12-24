import GRDB

extension AuditTransaction {
    public func entryRecord(id: Int64) throws -> EntryRecord? {
        try fetchOne(EntryRecord.filter(Column("id") == id))
    }

    /// Every entry including withdrawn and removed ones, oldest first.
    public func entryRecords() throws -> [EntryRecord] {
        try fetchAll(EntryRecord.order(Column("id")))
    }
}

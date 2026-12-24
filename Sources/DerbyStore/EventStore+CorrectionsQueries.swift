import GRDB

extension EventStore {
    public func loadEntryRecords() throws -> [EntryRecord] {
        try database.read { try EntryRecord.order(Column("id")).fetchAll($0) }
    }
}

extension AuditTransaction {
    public func hasAcceptedRuns(heat: Int64) throws -> Bool {
        try fetchCount(RunRecord.filter(Column("heat_id") == heat && Column("accepted_at") != nil)) > 0
    }
}

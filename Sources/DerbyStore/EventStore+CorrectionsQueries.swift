import GRDB

extension EventStore {
    public func loadEntryRecords() throws -> [EntryRecord] {
        try database.read { try EntryRecord.order(Column("id")).fetchAll($0) }
    }

    /// Every audit row a command wrote for the `run` table, oldest first.
    public func runAuditEntries(command: String) throws -> [AuditEntryRecord] {
        try database.read {
            try AuditEntryRecord.filter(Column("command") == command && Column("entity") == "run")
                .order(Column("id")).fetchAll($0)
        }
    }
}

extension AuditTransaction {
    public func runAuditEntries(command: String) throws -> [AuditEntryRecord] {
        try fetchAll(
            AuditEntryRecord.filter(Column("command") == command && Column("entity") == "run")
                .order(Column("id")))
    }

    public func hasAcceptedRuns(heat: Int64) throws -> Bool {
        try fetchCount(RunRecord.filter(Column("heat_id") == heat && Column("accepted_at") != nil)) > 0
    }
}

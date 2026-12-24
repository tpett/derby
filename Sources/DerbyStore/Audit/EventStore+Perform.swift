import Foundation
import GRDB

/// The open transaction of one command; every audit row it writes shares the command's group id.
public struct AuditTransaction {
    public let db: Database
    public let command: String
    public let groupID: String
    public let at: Timestamp

    @discardableResult
    public func record(
        entity: String, entityID: Int64?, field: String?, old: String?, new: String?,
        reason: String?
    ) throws -> AuditEntryRecord {
        var entry = AuditEntryRecord(
            at: at, command: command, groupID: groupID, entity: entity, entityID: entityID,
            field: field, old: old, new: new, reason: reason)
        try entry.insert(db)
        return entry
    }

    /// Inserts the record and audits it as a new row of its table; returns its row id.
    @discardableResult
    public func insert<Record: MutablePersistableRecord>(_ record: inout Record) throws -> Int64 {
        try record.insert(db)
        let rowID = db.lastInsertedRowID
        try self.record(
            entity: Record.databaseTableName, entityID: rowID, field: nil, old: nil, new: nil,
            reason: nil)
        return rowID
    }
}

extension EventStore {
    /// Runs one command as a single transaction. An error from `body` rolls back its changes and audit rows.
    @discardableResult
    public func perform<Result: Sendable>(
        _ command: String, at: Timestamp, groupID: String = UUID().uuidString,
        _ body: @Sendable (AuditTransaction) throws -> Result
    ) throws -> Result {
        try database.write { db in
            try body(AuditTransaction(db: db, command: command, groupID: groupID, at: at))
        }
    }
}

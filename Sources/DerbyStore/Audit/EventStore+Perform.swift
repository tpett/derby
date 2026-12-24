import Foundation
import GRDB

public enum AuditError: Error, Equatable {
    case nestedCommand
    case noFieldChanges
    case missingRowID
}

public struct FieldChange: Hashable, Sendable {
    public var field: String
    public var old: String?
    public var new: String?

    public init(field: String, old: String?, new: String?) {
        self.field = field
        self.old = old
        self.new = new
    }
}

public struct AuditTransaction {
    private let db: Database
    private let command: String
    private let groupID: String
    public let at: Timestamp

    fileprivate init(db: Database, command: String, groupID: String, at: Timestamp) {
        self.db = db
        self.command = command
        self.groupID = groupID
        self.at = at
    }

    @discardableResult
    public func insert<Record: MutablePersistableRecord>(
        _ record: inout Record, reason: String? = nil
    ) throws -> Int64 {
        try record.insert(db)
        let rowID = db.lastInsertedRowID
        try audit(Record.databaseTableName, rowID, nil, reason: reason)
        return rowID
    }

    public func update<Record: MutablePersistableRecord>(
        _ record: Record, changes: [FieldChange], reason: String?
    ) throws {
        guard !changes.isEmpty else { throw AuditError.noFieldChanges }
        let rowID = try rowID(of: record)
        try record.update(db)
        for change in changes {
            try audit(Record.databaseTableName, rowID, change, reason: reason)
        }
    }

    public func delete<Record: MutablePersistableRecord>(
        _ record: Record, reason: String?
    ) throws {
        let rowID = try rowID(of: record)
        try record.delete(db)
        try audit(Record.databaseTableName, rowID, nil, reason: reason)
    }

    /// A lane has no id of its own, so its audit row is keyed by the heat and the lane number.
    public func insertLane(_ lane: HeatLaneRecord) throws {
        try lane.insert(db)
        try audit(
            HeatLaneRecord.databaseTableName, lane.heatID,
            FieldChange(field: "lane \(lane.lane)", old: nil, new: String(lane.entryID)),
            reason: nil)
    }

    public func deleteLane(_ lane: HeatLaneRecord) throws {
        try lane.delete(db)
        try audit(
            HeatLaneRecord.databaseTableName, lane.heatID,
            FieldChange(field: "lane \(lane.lane)", old: String(lane.entryID), new: nil),
            reason: nil)
    }

    /// A membership row has no id of its own, so its audit row is keyed by its owner.
    public func insertMember(
        _ record: some PersistableRecord, owner: Int64, field: String, value: String
    ) throws {
        try record.insert(db)
        try audit(
            type(of: record).databaseTableName, owner,
            FieldChange(field: field, old: nil, new: value), reason: nil)
    }

    public func fetchAll<Record: FetchableRecord>(_ request: QueryInterfaceRequest<Record>) throws
        -> [Record]
    {
        try request.fetchAll(db)
    }

    public func fetchOne<Record: FetchableRecord>(_ request: QueryInterfaceRequest<Record>) throws
        -> Record?
    {
        try request.fetchOne(db)
    }

    public func fetchCount<Record>(_ request: QueryInterfaceRequest<Record>) throws -> Int {
        try request.fetchCount(db)
    }

    private func rowID(of record: some MutablePersistableRecord) throws -> Int64 {
        guard let id = try Int64.fromDatabaseValue(record.databaseDictionary["id"]?.databaseValue ?? .null)
        else { throw AuditError.missingRowID }
        return id
    }

    private func audit(
        _ entity: String, _ rowID: Int64, _ change: FieldChange?, reason: String?
    ) throws {
        var entry = AuditEntryRecord(
            at: at, command: command, groupID: groupID, entity: entity, entityID: rowID,
            field: change?.field, old: change?.old, new: change?.new, reason: reason)
        try entry.insert(db)
    }
}

extension EventStore {
    @discardableResult
    public func perform<Result: Sendable>(
        _ command: String, at: Timestamp, groupID: String = UUID().uuidString,
        _ body: @Sendable (AuditTransaction) throws -> Result
    ) throws -> Result {
        let marker = "derby.perform.\(ObjectIdentifier(self).hashValue)"
        guard Thread.current.threadDictionary[marker] == nil else {
            throw AuditError.nestedCommand
        }
        return try database.write { db in
            let flags = Thread.current.threadDictionary
            flags[marker] = true
            defer { flags.removeObject(forKey: marker) }
            return try body(AuditTransaction(db: db, command: command, groupID: groupID, at: at))
        }
    }
}

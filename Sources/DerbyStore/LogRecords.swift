import Foundation
import GRDB

public struct AuditEntryRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "audit_entry"

    public var id: Int64?
    public var at: Timestamp
    public var command: String
    /// Shared by every row one command writes in its transaction.
    public var groupID: String
    public var entity: String
    public var entityID: Int64?
    public var field: String?
    public var old: String?
    public var new: String?
    public var reason: String?

    public init(
        id: Int64? = nil, at: Timestamp, command: String, groupID: String, entity: String,
        entityID: Int64?, field: String?, old: String?, new: String?, reason: String?
    ) {
        self.id = id
        self.at = at
        self.command = command
        self.groupID = groupID
        self.entity = entity
        self.entityID = entityID
        self.field = field
        self.old = old
        self.new = new
        self.reason = reason
    }

    public init(row: Row) {
        id = row["id"]
        at = row["at"]
        command = row["command"]
        groupID = row["group_id"]
        entity = row["entity"]
        entityID = row["entity_id"]
        field = row["field"]
        old = row["old"]
        new = row["new"]
        reason = row["reason"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["at"] = at
        container["command"] = command
        container["group_id"] = groupID
        container["entity"] = entity
        container["entity_id"] = entityID
        container["field"] = field
        container["old"] = old
        container["new"] = new
        container["reason"] = reason
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public enum TimerDirection: String, Hashable, Sendable {
    case tx, rx
}

public struct TimerLogRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "timer_log"

    public var id: Int64?
    public var at: Timestamp
    public var direction: TimerDirection
    public var bytes: Data

    public init(id: Int64? = nil, at: Timestamp, direction: TimerDirection, bytes: Data) {
        self.id = id
        self.at = at
        self.direction = direction
        self.bytes = bytes
    }

    public init(row: Row) throws {
        id = row["id"]
        at = row["at"]
        direction = try row.rawEnum("direction")
        bytes = row["bytes"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["at"] = at
        container["direction"] = direction.rawValue
        container["bytes"] = bytes
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

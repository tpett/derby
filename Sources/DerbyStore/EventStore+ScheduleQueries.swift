import DerbyCore
import GRDB

public struct ScheduleState: Sendable {
    public var schedule: ScheduleRecord?
    /// By sequence, then id.
    public var heats: [HeatRecord]
    public var lanes: [HeatLaneRecord]
}

extension EventStore {
    public func loadScheduleState() throws -> ScheduleState {
        try database.read { db in
            ScheduleState(
                schedule: try ScheduleRecord.order(Column("id").desc).fetchOne(db),
                heats: try HeatRecord.order(Column("sequence"), Column("id")).fetchAll(db),
                lanes: try HeatLaneRecord.order(Column("heat_id"), Column("lane")).fetchAll(db))
        }
    }
}

extension EventStore {
    public func loadRunRecords() throws -> [RunRecord] {
        try database.read { try RunRecord.order(Column("id")).fetchAll($0) }
    }
}

extension AuditTransaction {
    public func levelRecords() throws -> [LevelRecord] {
        try fetchAll(LevelRecord.order(Column("sort_order"), Column("id")))
    }

    public func scheduleRecords() throws -> [ScheduleRecord] {
        try fetchAll(ScheduleRecord.order(Column("id")))
    }

    /// By sequence, then id.
    public func heatRecords() throws -> [HeatRecord] {
        try fetchAll(HeatRecord.order(Column("sequence"), Column("id")))
    }

    public func heatRecord(id: Int64) throws -> HeatRecord? {
        try fetchOne(HeatRecord.filter(Column("id") == id))
    }

    public func heatLaneRecords() throws -> [HeatLaneRecord] {
        try fetchAll(HeatLaneRecord.order(Column("heat_id"), Column("lane")))
    }

    public func runRecords() throws -> [RunRecord] {
        try fetchAll(RunRecord.order(Column("id")))
    }
}

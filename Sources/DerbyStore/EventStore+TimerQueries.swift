import DerbyCore
import Foundation
import GRDB

extension EventStore {
    public func heatRecord(id: Int64) throws -> HeatRecord? {
        try database.read { try HeatRecord.fetchOne($0, key: id) }
    }

    /// Lanes whose car is neither withdrawn nor removed; the `HeatLane` rows of the others stay.
    public func occupiedHeatLanes(heat: Int64) throws -> [HeatLaneRecord] {
        try database.read { db in
            let lanes = try HeatLaneRecord.filter(Column("heat_id") == heat).order(Column("lane"))
                .fetchAll(db)
            let present = try Self.presentEntryIDs(lanes.map(\.entryID), in: db)
            return lanes.filter { present.contains($0.entryID) }
        }
    }

    public func heatInPlay() throws -> HeatRecord? {
        try database.read {
            try HeatRecord.filter([HeatStatus.armed, .running].map(\.rawValue).contains(Column("status")))
                .fetchOne($0)
        }
    }

    public func hasUnacceptedRuns(heat: Int64) throws -> Bool {
        try database.read {
            try RunRecord.filter(Column("heat_id") == heat && Column("accepted_at") == nil)
                .fetchCount($0) > 0
        }
    }

    /// Timer traffic is a log, not a command: it is never audited.
    public func appendTimerLog(at: Timestamp, direction: TimerDirection, bytes: Data) throws {
        try database.write { db in
            var record = TimerLogRecord(at: at, direction: direction, bytes: bytes)
            try record.insert(db)
        }
    }

    /// The newest `limit` rows, oldest first; nil reads them all.
    public func timerLog(newest limit: Int?) throws -> [TimerLogRecord] {
        try database.read { db in
            let newestFirst = TimerLogRecord.order(Column("id").desc)
            let rows =
                try limit.map { try newestFirst.limit(max($0, 0)).fetchAll(db) }
                ?? newestFirst.fetchAll(db)
            return rows.reversed()
        }
    }

    /// Inbound bytes logged after row `id`, summed by the database.
    public func timerBytesReceived(after id: Int64) throws -> Int {
        try database.read {
            try Int.fetchOne(
                $0,
                sql: "SELECT COALESCE(SUM(LENGTH(bytes)), 0) FROM timer_log WHERE id > ? AND direction = 'rx'",
                arguments: [id]) ?? 0
        }
    }

    private static func presentEntryIDs(_ ids: [Int64], in db: Database) throws -> Set<Int64> {
        let entries = try EntryRecord.filter(
            ids.contains(Column("id")) && Column("withdrawn_at") == nil
                && Column("removed_at") == nil
        ).fetchAll(db)
        return Set(entries.compactMap(\.id))
    }
}

extension AuditTransaction {
    public func activeHeatRecords() throws -> [HeatRecord] {
        try fetchAll(
            HeatRecord.filter(
                [HeatStatus.staged, .armed, .running].map(\.rawValue).contains(Column("status"))
            ).order(Column("sequence"), Column("id")))
    }

    public func occupiedHeatLanes(heat: Int64) throws -> [HeatLaneRecord] {
        let lanes = try fetchAll(HeatLaneRecord.filter(Column("heat_id") == heat).order(Column("lane")))
        let present = try fetchAll(
            EntryRecord.filter(
                lanes.map(\.entryID).contains(Column("id")) && Column("withdrawn_at") == nil
                    && Column("removed_at") == nil))
        let ids = Set(present.compactMap(\.id))
        return lanes.filter { ids.contains($0.entryID) }
    }

    public func unacceptedRuns(heat: Int64) throws -> [RunRecord] {
        try fetchAll(
            RunRecord.filter(Column("heat_id") == heat && Column("accepted_at") == nil)
                .order(Column("attempt"), Column("lane")))
    }

    public func nextRunAttempt(heat: Int64) throws -> Int {
        let runs = try fetchAll(RunRecord.filter(Column("heat_id") == heat))
        return (runs.map(\.attempt).max() ?? 0) + 1
    }
}

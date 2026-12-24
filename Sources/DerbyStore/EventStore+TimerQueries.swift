import DerbyCore
import Foundation
import GRDB

extension EventStore {
    public func heatRecord(id: Int64) throws -> HeatRecord? {
        try database.read { try HeatRecord.fetchOne($0, key: id) }
    }

    public func heatLaneRecords(heat: Int64) throws -> [HeatLaneRecord] {
        try database.read {
            try HeatLaneRecord.filter(Column("heat_id") == heat).order(Column("lane")).fetchAll($0)
        }
    }

    /// The Armed or Running heat, if any.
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
}

extension AuditTransaction {
    /// Staged, Armed and Running heats, in sequence order.
    public func activeHeatRecords() throws -> [HeatRecord] {
        try fetchAll(
            HeatRecord.filter(
                [HeatStatus.staged, .armed, .running].map(\.rawValue).contains(Column("status"))
            ).order(Column("sequence"), Column("id")))
    }

    public func heatLaneRecords(heat: Int64) throws -> [HeatLaneRecord] {
        try fetchAll(HeatLaneRecord.filter(Column("heat_id") == heat).order(Column("lane")))
    }

    /// Runs with no `accepted_at`: the heat's pending result.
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

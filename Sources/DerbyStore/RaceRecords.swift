import DerbyCore
import Foundation
import GRDB

public struct ScheduleRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "schedule"

    public var id: Int64?
    public var seed: UInt64
    public var offsets: [Int]
    public var grouping: Grouping
    public var createdAt: Timestamp

    public init(
        id: Int64? = nil, seed: UInt64, offsets: [Int], grouping: Grouping, createdAt: Timestamp
    ) {
        self.id = id
        self.seed = seed
        self.offsets = offsets
        self.grouping = grouping
        self.createdAt = createdAt
    }

    public init(row: Row) throws {
        id = row["id"]
        seed = UInt64(bitPattern: row["seed"] as Int64)
        let json: String = row["offsets"]
        offsets = try JSONDecoder().decode([Int].self, from: Data(json.utf8))
        grouping = try row.rawEnum("grouping")
        createdAt = row["created_at"]
    }

    public func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id
        container["seed"] = Int64(bitPattern: seed)
        container["offsets"] = String(decoding: try JSONEncoder().encode(offsets), as: UTF8.self)
        container["grouping"] = grouping.rawValue
        container["created_at"] = createdAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct HeatRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "heat"

    public var id: Int64?
    public var stage: HeatStage
    public var groupKey: String
    /// Reserved; always 1.
    public var round: Int
    public var sequence: Int
    public var kind: HeatKind
    public var counts: Bool
    public var status: HeatStatus
    public var scheduleID: Int64?

    public init(
        id: Int64? = nil, stage: HeatStage, groupKey: String, round: Int = 1, sequence: Int,
        kind: HeatKind, counts: Bool, status: HeatStatus, scheduleID: Int64?
    ) {
        self.id = id
        self.stage = stage
        self.groupKey = groupKey
        self.round = round
        self.sequence = sequence
        self.kind = kind
        self.counts = counts
        self.status = status
        self.scheduleID = scheduleID
    }

    public init(row: Row) throws {
        id = row["id"]
        stage = try row.rawEnum("stage")
        groupKey = row["group_key"]
        round = row["round"]
        sequence = row["sequence"]
        kind = try row.rawEnum("kind")
        counts = row["counts"]
        status = try row.rawEnum("status")
        scheduleID = row["schedule_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["stage"] = stage.rawValue
        container["group_key"] = groupKey
        container["round"] = round
        container["sequence"] = sequence
        container["kind"] = kind.rawValue
        container["counts"] = counts
        container["status"] = status.rawValue
        container["schedule_id"] = scheduleID
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct HeatLaneRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "heat_lane"

    public var heatID: Int64
    public var lane: Int
    public var entryID: Int64

    public init(heatID: Int64, lane: Int, entryID: Int64) {
        self.heatID = heatID
        self.lane = lane
        self.entryID = entryID
    }

    public init(row: Row) {
        heatID = row["heat_id"]
        lane = row["lane"]
        entryID = row["entry_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["heat_id"] = heatID
        container["lane"] = lane
        container["entry_id"] = entryID
    }
}

/// A pending result is a run whose `acceptedAt` is nil.
public struct RunRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "run"

    public var id: Int64?
    public var heatID: Int64
    public var attempt: Int
    public var lane: Int
    public var entryID: Int64
    public var timeUs: Int?
    public var outcome: LaneOutcome
    public var source: PendingResult.Source
    public var acceptedAt: Timestamp?

    public init(
        id: Int64? = nil, heatID: Int64, attempt: Int, lane: Int, entryID: Int64, timeUs: Int?,
        outcome: LaneOutcome, source: PendingResult.Source, acceptedAt: Timestamp?
    ) {
        self.id = id
        self.heatID = heatID
        self.attempt = attempt
        self.lane = lane
        self.entryID = entryID
        self.timeUs = timeUs
        self.outcome = outcome
        self.source = source
        self.acceptedAt = acceptedAt
    }

    public init(row: Row) throws {
        id = row["id"]
        heatID = row["heat_id"]
        attempt = row["attempt"]
        lane = row["lane"]
        entryID = row["entry_id"]
        timeUs = row["time_us"]
        outcome = try row.rawEnum("outcome")
        source = try row.rawEnum("source")
        acceptedAt = row["accepted_at"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["heat_id"] = heatID
        container["attempt"] = attempt
        container["lane"] = lane
        container["entry_id"] = entryID
        container["time_us"] = timeUs
        container["outcome"] = outcome.rawValue
        container["source"] = source.rawValue
        container["accepted_at"] = acceptedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

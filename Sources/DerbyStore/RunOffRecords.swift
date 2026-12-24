import DerbyCore
import GRDB

public struct RunOffRoundRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "run_off_round"

    public var id: Int64?
    public var method: LaneAssignmentMethod
    /// Reproduces a random draw; nil for the Race Judge's choice.
    public var seed: UInt64?
    public var createdAt: Timestamp

    public init(
        id: Int64? = nil, method: LaneAssignmentMethod, seed: UInt64?, createdAt: Timestamp
    ) {
        self.id = id
        self.method = method
        self.seed = seed
        self.createdAt = createdAt
    }

    public init(row: Row) throws {
        id = row["id"]
        method = try row.rawEnum("method")
        seed = (row["seed"] as Int64?).map { UInt64(bitPattern: $0) }
        createdAt = row["created_at"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["method"] = method.rawValue
        container["seed"] = seed.map { Int64(bitPattern: $0) }
        container["created_at"] = createdAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct RunOffRoundEntryRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "run_off_round_entry"

    public var roundID: Int64
    public var entryID: Int64

    public init(roundID: Int64, entryID: Int64) {
        self.roundID = roundID
        self.entryID = entryID
    }

    public init(row: Row) {
        roundID = row["round_id"]
        entryID = row["entry_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["round_id"] = roundID
        container["entry_id"] = entryID
    }
}

public struct RunOffRoundHeatRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "run_off_round_heat"

    public var roundID: Int64
    public var heatID: Int64

    public init(roundID: Int64, heatID: Int64) {
        self.roundID = roundID
        self.heatID = heatID
    }

    public init(row: Row) {
        roundID = row["round_id"]
        heatID = row["heat_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["round_id"] = roundID
        container["heat_id"] = heatID
    }
}

/// A run-off round as stored: the canonical source of which cars it settles and which heats it ran.
public struct StoredRunOffRound: Hashable, Sendable {
    public var record: RunOffRoundRecord
    public var entries: [EntryID]
    public var heatIDs: [Int]

    public var round: RunOffRound { RunOffRound(tied: Set(entries), heatIDs: Set(heatIDs)) }

    static func assemble(
        rounds: [RunOffRoundRecord], entries: [RunOffRoundEntryRecord],
        heats: [RunOffRoundHeatRecord]
    ) -> [StoredRunOffRound] {
        let cars = Dictionary(grouping: entries, by: \.roundID)
        let ran = Dictionary(grouping: heats, by: \.roundID)
        return rounds.map { record in
            StoredRunOffRound(
                record: record,
                entries: (cars[record.id!] ?? []).map { EntryID($0.entryID) }.sorted(),
                heatIDs: (ran[record.id!] ?? []).map { Int($0.heatID) }.sorted())
        }
    }

    static func fetchAll(_ db: Database) throws -> [StoredRunOffRound] {
        assemble(
            rounds: try RunOffRoundRecord.order(Column("id")).fetchAll(db),
            entries: try RunOffRoundEntryRecord.fetchAll(db),
            heats: try RunOffRoundHeatRecord.fetchAll(db))
    }
}

extension EventStore {
    public func loadRunOffRounds() throws -> [StoredRunOffRound] {
        try database.read { try StoredRunOffRound.fetchAll($0) }
    }

    func runOffRounds(in db: Database) throws -> [StoredRunOffRound] {
        try StoredRunOffRound.fetchAll(db)
    }
}

extension AuditTransaction {
    public func runOffRounds() throws -> [StoredRunOffRound] {
        StoredRunOffRound.assemble(
            rounds: try fetchAll(RunOffRoundRecord.order(Column("id"))),
            entries: try fetchAll(RunOffRoundEntryRecord.all()),
            heats: try fetchAll(RunOffRoundHeatRecord.all()))
    }

    public func insertRunOffEntry(_ record: RunOffRoundEntryRecord) throws {
        try insertMember(
            record, owner: record.roundID, field: "entry", value: String(record.entryID))
    }

    public func insertRunOffHeat(_ record: RunOffRoundHeatRecord) throws {
        try insertMember(
            record, owner: record.roundID, field: "heat", value: String(record.heatID))
    }

    public func runOffRoundHeat(heat id: Int64) throws -> RunOffRoundHeatRecord? {
        try fetchOne(RunOffRoundHeatRecord.filter(Column("heat_id") == id))
    }
}

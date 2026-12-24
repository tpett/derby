import DerbyCore
import GRDB

public struct LevelRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "level"

    public var id: Int64?
    public var name: String
    public var sortOrder: Int
    public var enabled: Bool

    public init(id: Int64? = nil, name: String, sortOrder: Int, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.enabled = enabled
    }

    public init(row: Row) {
        id = row["id"]
        name = row["name"]
        sortOrder = row["sort_order"]
        enabled = row["enabled"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["sort_order"] = sortOrder
        container["enabled"] = enabled
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct EntryRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "entry"

    public var id: Int64?
    public var racerName: String
    public var carName: String
    public var carNumber: Int?
    public var levelID: LevelID?
    public var `class`: RacerClass
    public var bodyType: BodyType
    public var checkedIn: Bool
    public var weight: Weight?
    public var inspection: Inspection
    public var overrideReady: Bool
    public var withdrawnAt: Timestamp?
    public var removedAt: Timestamp?
    public var removedReason: String?
    /// Jumped-rail runs discarded before acceptance; they still count as the car's jumped rails.
    public var discardedJumpedRails: Int

    public init(
        id: Int64? = nil, racerName: String, carName: String, carNumber: Int?, levelID: LevelID?,
        class: RacerClass, bodyType: BodyType, checkedIn: Bool = false, weight: Weight? = nil,
        inspection: Inspection = .none, overrideReady: Bool = false,
        withdrawnAt: Timestamp? = nil, removedAt: Timestamp? = nil, removedReason: String? = nil,
        discardedJumpedRails: Int = 0
    ) {
        self.id = id
        self.racerName = racerName
        self.carName = carName
        self.carNumber = carNumber
        self.levelID = levelID
        self.class = `class`
        self.bodyType = bodyType
        self.checkedIn = checkedIn
        self.weight = weight
        self.inspection = inspection
        self.overrideReady = overrideReady
        self.withdrawnAt = withdrawnAt
        self.removedAt = removedAt
        self.removedReason = removedReason
        self.discardedJumpedRails = discardedJumpedRails
    }

    public init(row: Row) throws {
        id = row["id"]
        racerName = row["racer_name"]
        carName = row["car_name"]
        carNumber = row["car_number"]
        levelID = (row["level_id"] as Int64?).map(LevelID.init)
        `class` = try row.rawEnum("class")
        bodyType = try row.rawEnum("body_type")
        checkedIn = row["checked_in"]
        weight = (row["weight"] as Int?).map { Weight(hundredths: $0) }
        inspection = try row.rawEnum("inspection")
        overrideReady = row["override_ready"]
        withdrawnAt = row["withdrawn_at"]
        removedAt = row["removed_at"]
        removedReason = row["removed_reason"]
        discardedJumpedRails = row["discarded_jumped_rails"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["racer_name"] = racerName
        container["car_name"] = carName
        container["car_number"] = carNumber
        container["level_id"] = levelID?.rawValue
        container["class"] = `class`.rawValue
        container["body_type"] = bodyType.rawValue
        container["checked_in"] = checkedIn
        container["weight"] = weight?.hundredths
        container["inspection"] = inspection.rawValue
        container["override_ready"] = overrideReady
        container["withdrawn_at"] = withdrawnAt
        container["removed_at"] = removedAt
        container["removed_reason"] = removedReason
        container["discarded_jumped_rails"] = discardedJumpedRails
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct PhotoRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "photo"

    public var id: Int64?
    public var entryID: Int64
    public var originalFile: String
    public var cropFile: String?
    public var takenAt: Timestamp?

    public init(
        id: Int64? = nil, entryID: Int64, originalFile: String, cropFile: String? = nil,
        takenAt: Timestamp? = nil
    ) {
        self.id = id
        self.entryID = entryID
        self.originalFile = originalFile
        self.cropFile = cropFile
        self.takenAt = takenAt
    }

    public init(row: Row) {
        id = row["id"]
        entryID = row["entry_id"]
        originalFile = row["original_file"]
        cropFile = row["crop_file"]
        takenAt = row["taken_at"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["entry_id"] = entryID
        container["original_file"] = originalFile
        container["crop_file"] = cropFile
        container["taken_at"] = takenAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct JudgeRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "judge"

    public var id: Int64?
    public var name: String
    public var sortOrder: Int

    public init(id: Int64? = nil, name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }

    public init(row: Row) {
        id = row["id"]
        name = row["name"]
        sortOrder = row["sort_order"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["name"] = name
        container["sort_order"] = sortOrder
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

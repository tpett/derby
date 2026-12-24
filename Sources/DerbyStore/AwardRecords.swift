import DerbyCore
import GRDB

public struct VoteRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "vote"

    public var id: Int64?
    public var judgeID: Int64
    public var award: String
    public var levelID: AwardDimension<LevelID>
    public var bodyType: AwardDimension<BodyType>
    public var entryID: Int64

    public init(
        id: Int64? = nil, judgeID: Int64, award: String, levelID: AwardDimension<LevelID>,
        bodyType: AwardDimension<BodyType>, entryID: Int64
    ) {
        self.id = id
        self.judgeID = judgeID
        self.award = award
        self.levelID = levelID
        self.bodyType = bodyType
        self.entryID = entryID
    }

    public init(row: Row) throws {
        id = row["id"]
        judgeID = row["judge_id"]
        award = row["award"]
        levelID = try .decode(row, "level_id")
        bodyType = try .decode(row, "body_type")
        entryID = row["entry_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["judge_id"] = judgeID
        container["award"] = award
        container["level_id"] = levelID.storageText
        container["body_type"] = bodyType.storageText
        container["entry_id"] = entryID
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct AwardRulingRecord: Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "award_ruling"

    public var id: Int64?
    public var award: String
    public var levelID: AwardDimension<LevelID>
    public var bodyType: AwardDimension<BodyType>
    public var entryID: Int64

    public init(
        id: Int64? = nil, award: String, levelID: AwardDimension<LevelID>,
        bodyType: AwardDimension<BodyType>, entryID: Int64
    ) {
        self.id = id
        self.award = award
        self.levelID = levelID
        self.bodyType = bodyType
        self.entryID = entryID
    }

    public init(row: Row) throws {
        id = row["id"]
        award = row["award"]
        levelID = try .decode(row, "level_id")
        bodyType = try .decode(row, "body_type")
        entryID = row["entry_id"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = id
        container["award"] = award
        container["level_id"] = levelID.storageText
        container["body_type"] = bodyType.storageText
        container["entry_id"] = entryID
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

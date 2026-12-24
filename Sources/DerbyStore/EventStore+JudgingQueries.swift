import DerbyCore
import GRDB

public struct JudgingState: Sendable {
    public var judges: [JudgeRecord]
    public var votes: [VoteRecord]
    public var rulings: [AwardRulingRecord]
}

extension EventStore {
    func loadJudgingState(_ db: Database) throws -> JudgingState {
        JudgingState(
            judges: try JudgeRecord.order(Column("sort_order"), Column("id")).fetchAll(db),
            votes: try VoteRecord.order(Column("id")).fetchAll(db),
            rulings: try AwardRulingRecord.order(Column("id")).fetchAll(db))
    }
}

extension AwardKey {
    public var storedLevel: AwardDimension<LevelID> {
        switch level {
        case .all: .all
        case .only(let id): .value(id)
        }
    }

    public var storedBodyType: AwardDimension<BodyType> {
        switch bodyType {
        case .all: .all
        case .only(let body): .value(body)
        }
    }

    public init?(award: String, level: AwardDimension<LevelID>, bodyType: AwardDimension<BodyType>) {
        guard let award = DesignAward(rawValue: award) else { return nil }
        self.init(
            award: award,
            level: {
                switch level {
                case .all: .all
                case .value(let id): .only(id)
                }
            }(),
            bodyType: {
                switch bodyType {
                case .all: .all
                case .value(let body): .only(body)
                }
            }())
    }
}

extension VoteRecord {
    public init(judge: JudgeID, key: AwardKey, entry: EntryID) {
        self.init(
            judgeID: judge.rawValue, award: key.award.rawValue, levelID: key.storedLevel,
            bodyType: key.storedBodyType, entryID: entry.rawValue)
    }

    public var vote: Vote? {
        AwardKey(award: award, level: levelID, bodyType: bodyType).map {
            Vote(judge: JudgeID(judgeID), key: $0, entry: EntryID(entryID))
        }
    }
}

extension AwardRulingRecord {
    public init(key: AwardKey, entry: EntryID) {
        self.init(
            award: key.award.rawValue, levelID: key.storedLevel, bodyType: key.storedBodyType,
            entryID: entry.rawValue)
    }

    public var ruling: AwardRuling? {
        AwardKey(award: award, level: levelID, bodyType: bodyType).map {
            AwardRuling(key: $0, entry: EntryID(entryID))
        }
    }
}

extension AuditTransaction {
    public func judgeRecord(id: JudgeID) throws -> JudgeRecord? {
        try fetchOne(JudgeRecord.filter(Column("id") == id.rawValue))
    }

    /// In display order.
    public func judgeRecords() throws -> [JudgeRecord] {
        try fetchAll(JudgeRecord.order(Column("sort_order"), Column("id")))
    }

    public func voteRecords() throws -> [VoteRecord] {
        try fetchAll(VoteRecord.order(Column("id")))
    }

    public func voteRecords(judge: JudgeID) throws -> [VoteRecord] {
        try fetchAll(VoteRecord.filter(Column("judge_id") == judge.rawValue).order(Column("id")))
    }

    public func voteRecord(judge: JudgeID, key: AwardKey) throws -> VoteRecord? {
        try fetchOne(
            VoteRecord.filter(
                Column("judge_id") == judge.rawValue && Column("award") == key.award.rawValue
                    && Column("level_id") == key.storedLevel.storageText
                    && Column("body_type") == key.storedBodyType.storageText))
    }

    public func rulingRecords() throws -> [AwardRulingRecord] {
        try fetchAll(AwardRulingRecord.order(Column("id")))
    }

    public func rulingRecord(key: AwardKey) throws -> AwardRulingRecord? {
        try fetchOne(
            AwardRulingRecord.filter(
                Column("award") == key.award.rawValue
                    && Column("level_id") == key.storedLevel.storageText
                    && Column("body_type") == key.storedBodyType.storageText))
    }

    public func levelRecords() throws -> [LevelRecord] {
        try fetchAll(LevelRecord.order(Column("sort_order"), Column("id")))
    }
}

import DerbyCore
import DerbyStore
import Foundation
import GRDB

@testable import DerbyEngine

let creativeWoodL1 = AwardKey(
    award: .mostCreative, level: .only(LevelID(1)), bodyType: .only(.wood))
let patrioticWoodL1 = AwardKey(
    award: .mostPatriotic, level: .only(LevelID(1)), bodyType: .only(.wood))
let creativeWoodL2 = AwardKey(
    award: .mostCreative, level: .only(LevelID(2)), bodyType: .only(.wood))

extension EngineHarness {
    func judges(_ count: Int) throws -> [JudgeID] {
        try (1...count).map { try engine.addJudge("Judge \($0)") }
    }

    func cars(_ count: Int, level: Int64 = 1) throws -> [EntryID] {
        defer { try? engine.reload() }
        return try (1...count).map {
            EntryID(try addEntry(number: $0 + Int(level) * 100, level: level))
        }
    }

    func voteRows() throws -> [VoteRecord] {
        try store.database.read { try VoteRecord.order(Column("id")).fetchAll($0) }
    }

    func rulingRows() throws -> [AwardRulingRecord] {
        try store.database.read { try AwardRulingRecord.order(Column("id")).fetchAll($0) }
    }

    func judgeRows() throws -> [JudgeRecord] {
        try store.database.read { try JudgeRecord.order(Column("id")).fetchAll($0) }
    }

    func result(_ key: AwardKey) -> DesignAwardResult? {
        engine.snapshot.judging.report.awards.first { $0.key == key }
    }
}

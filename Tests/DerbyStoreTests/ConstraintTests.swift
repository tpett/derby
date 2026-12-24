import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct ConstraintTests {
    private static let merges: [(AwardDimension<LevelID>, AwardDimension<BodyType>)] = [
        (.value(LevelID(1)), .value(.wood)),
        (.all, .value(.wood)),
        (.value(LevelID(1)), .all),
        (.all, .all),
    ]

    private func seed(_ db: Database) throws -> (judges: [Int64], entry: Int64) {
        var entry = EntryRecord(
            racerName: "A", carName: "B", carNumber: 1, levelID: nil, class: .open, bodyType: .wood)
        try entry.insert(db)
        var j1 = JudgeRecord(name: "J1", sortOrder: 1)
        var j2 = JudgeRecord(name: "J2", sortOrder: 2)
        try j1.insert(db)
        try j2.insert(db)
        return ([try #require(j1.id), try #require(j2.id)], try #require(entry.id))
    }

    @Test(arguments: merges)
    func voteKeyHoldsForEveryMergeSetting(
        level: AwardDimension<LevelID>, body: AwardDimension<BodyType>
    ) throws {
        try withStore { store in
            try store.database.write { db in
                let (judges, entry) = try seed(db)
                func vote(judge: Int64, award: String = "most_creative") -> VoteRecord {
                    VoteRecord(
                        judgeID: judge, award: award, levelID: level, bodyType: body, entryID: entry)
                }
                var first = vote(judge: judges[0])
                try first.insert(db)

                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        var dup = vote(judge: judges[0])
                        try dup.insert(db)
                        return .commit
                    }
                }
                var otherJudge = vote(judge: judges[1])
                try otherJudge.insert(db)
                var otherAward = vote(judge: judges[0], award: "most_patriotic")
                try otherAward.insert(db)
                #expect(try VoteRecord.fetchCount(db) == 3)
            }
        }
    }

    @Test func allSentinelIsDistinctFromAnyConcreteDimension() throws {
        try withStore { store in
            try store.database.write { db in
                let (judges, entry) = try seed(db)
                for (level, body) in Self.merges {
                    var v = VoteRecord(
                        judgeID: judges[0], award: "a", levelID: level, bodyType: body,
                        entryID: entry)
                    try v.insert(db)
                }
                #expect(try VoteRecord.fetchCount(db) == 4)
                let stored = try Row.fetchAll(db, sql: "SELECT level_id, body_type FROM vote")
                #expect(stored.allSatisfy { ($0["level_id"] as String?) != nil && ($0["body_type"] as String?) != nil })
                #expect(stored.contains { ($0["level_id"] as String) == "all" })
            }
        }
    }

    @Test func voteRejectsNullDimensionsAndUnknownBodyType() throws {
        try withStore { store in
            try store.database.write { db in
                let (judges, entry) = try seed(db)
                for (level, body) in [("NULL", "'all'"), ("'all'", "NULL"), ("'all'", "'metal'")] {
                    #expect(throws: DatabaseError.self) {
                        try db.inSavepoint {
                            try db.execute(
                                sql: """
                                    INSERT INTO vote (judge_id, award, level_id, body_type, entry_id)
                                    VALUES (\(judges[0]), 'a', \(level), \(body), \(entry))
                                    """)
                            return .commit
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: merges)
    func rulingKeyHoldsForEveryMergeSetting(
        level: AwardDimension<LevelID>, body: AwardDimension<BodyType>
    ) throws {
        try withStore { store in
            try store.database.write { db in
                let (_, entry) = try seed(db)
                var first = AwardRulingRecord(
                    award: "a", levelID: level, bodyType: body, entryID: entry)
                try first.insert(db)
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        var dup = AwardRulingRecord(
                            award: "a", levelID: level, bodyType: body, entryID: entry)
                        try dup.insert(db)
                        return .commit
                    }
                }
            }
        }
    }

    @Test func carNumberIsUnique() throws {
        try withStore { store in
            try store.database.write { db in
                var a = EntryRecord(
                    racerName: "A", carName: "B", carNumber: 5, levelID: nil, class: .open,
                    bodyType: .wood)
                try a.insert(db)
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        var b = EntryRecord(
                            racerName: "C", carName: "D", carNumber: 5, levelID: nil,
                            class: .open, bodyType: .wood)
                        try b.insert(db)
                        return .commit
                    }
                }
            }
        }
    }

    @Test func foreignKeysRejectDanglingReferences() throws {
        try withStore { store in
            #expect(throws: DatabaseError.self) {
                try store.database.write { db in
                    var entry = EntryRecord(
                        racerName: "A", carName: "B", carNumber: 1, levelID: LevelID(9999),
                        class: .official, bodyType: .wood)
                    try entry.insert(db)
                }
            }
            #expect(throws: DatabaseError.self) {
                try store.database.write { db in
                    try HeatLaneRecord(heatID: 1, lane: 1, entryID: 1).insert(db)
                }
            }
        }
    }

    @Test func runTimeIsNullUnlessFinished() throws {
        try withStore { store in
            try store.database.write { db in
                let (_, entry) = try seed(db)
                var heat = HeatRecord(
                    stage: .main, groupKey: "g", round: 1, sequence: 1, kind: .scheduled,
                    counts: true, status: .queued, scheduleID: nil)
                try heat.insert(db)
                let heatID = try #require(heat.id)
                for outcome in [LaneOutcome.dnf, .jumpedRail, .disabled] {
                    #expect(throws: DatabaseError.self) {
                        try db.inSavepoint {
                            var run = RunRecord(
                                heatID: heatID, attempt: 1, lane: 1, entryID: entry, timeUs: 5,
                                outcome: outcome, source: .timer, acceptedAt: nil)
                            try run.insert(db)
                            return .commit
                        }
                    }
                }
            }
        }
    }

    @Test func attemptsOfOneLaneAreDistinctButNotDuplicable() throws {
        try withStore { store in
            try store.database.write { db in
                let (_, entry) = try seed(db)
                var heat = HeatRecord(
                    stage: .main, groupKey: "g", round: 1, sequence: 1, kind: .scheduled,
                    counts: true, status: .queued, scheduleID: nil)
                try heat.insert(db)
                let heatID = try #require(heat.id)
                func run(_ attempt: Int) -> RunRecord {
                    RunRecord(
                        heatID: heatID, attempt: attempt, lane: 1, entryID: entry, timeUs: 1,
                        outcome: .finished, source: .timer, acceptedAt: nil)
                }
                var one = run(1)
                var two = run(2)
                try one.insert(db)
                try two.insert(db)
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        var dup = run(2)
                        try dup.insert(db)
                        return .commit
                    }
                }
            }
        }
    }

    @Test func oneCarCannotSitInTwoLanesOfAHeat() throws {
        try withStore { store in
            try store.database.write { db in
                let (_, entry) = try seed(db)
                var heat = HeatRecord(
                    stage: .main, groupKey: "g", round: 1, sequence: 1, kind: .scheduled,
                    counts: true, status: .queued, scheduleID: nil)
                try heat.insert(db)
                let heatID = try #require(heat.id)
                var other = EntryRecord(
                    racerName: "C", carName: "D", carNumber: 2, levelID: nil, class: .open,
                    bodyType: .wood)
                try other.insert(db)
                let otherID = try #require(other.id)
                try HeatLaneRecord(heatID: heatID, lane: 1, entryID: entry).insert(db)
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        try HeatLaneRecord(heatID: heatID, lane: 2, entryID: entry).insert(db)
                        return .commit
                    }
                }
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        try HeatLaneRecord(heatID: heatID, lane: 1, entryID: otherID).insert(db)
                        return .commit
                    }
                }
            }
        }
    }

    @Test func officialEntryRequiresALevel() throws {
        try withStore { store in
            #expect(throws: DatabaseError.self) {
                try store.database.write { db in
                    var entry = EntryRecord(
                        racerName: "A", carName: "B", carNumber: 1, levelID: nil,
                        class: .official, bodyType: .wood)
                    try entry.insert(db)
                }
            }
        }
    }

    @Test(arguments: [0, 2, -1])
    func reservedHeatRoundMustBeOne(round: Int) throws {
        try withStore { store in
            #expect(throws: DatabaseError.self) {
                try store.database.write { db in
                    var heat = HeatRecord(
                        stage: .main, groupKey: "g", round: round, sequence: 1,
                        kind: .scheduled, counts: true, status: .queued, scheduleID: nil)
                    try heat.insert(db)
                }
            }
        }
    }

    @Test func enumColumnsRejectUnknownValues() throws {
        try withStore { store in
            let bad = [
                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type, inspection) VALUES ('a','b',1,'pro','wood','none')",
                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type, inspection) VALUES ('a','b',1,'open','metal','none')",
                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type, inspection) VALUES ('a','b',1,'open','wood','maybe')",
                "INSERT INTO heat (stage, group_key, round, sequence, kind, counts, status) VALUES ('semi','g',1,1,'scheduled',1,'queued')",
                "INSERT INTO heat (stage, group_key, round, sequence, kind, counts, status) VALUES ('main','g',1,1,'scheduled',1,'paused')",
                "INSERT INTO timer_log (at, direction, bytes) VALUES (1,'up',x'00')",
            ]
            for sql in bad {
                #expect(throws: DatabaseError.self) {
                    try store.database.write { try $0.execute(sql: sql) }
                }
            }
        }
    }
}

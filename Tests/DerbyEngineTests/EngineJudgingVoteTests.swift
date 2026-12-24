import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineJudgingVoteTests {
    @Test func castingAVoteStoresItAndPublishesTheResult() async throws {
        try await withEngine(now: at(9)) { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            let rows = try h.voteRows()
            #expect(rows.count == 1)
            #expect(rows[0].judgeID == judges[0].rawValue)
            #expect(rows[0].award == "mostCreative")
            #expect(rows[0].levelID == .value(LevelID(1)))
            #expect(rows[0].bodyType == .value(.wood))
            #expect(rows[0].entryID == cars[0].rawValue)
            #expect(h.engine.snapshot.judging.votes == [
                Vote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            ])
            #expect(h.result(creativeWoodL1)?.tally == [cars[0]: 1])
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 2))
            #expect(try h.rows("cast-vote").count == 1)
        }
    }

    @Test func changingAVoteReplacesItAndLogsTheOldAndNewCar() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[1])
            #expect(try h.voteRows().map(\.entryID) == [cars[1].rawValue])
            let change = try h.rows("cast-vote").last
            #expect(change?.field == "entry_id")
            #expect(change?.old == String(cars[0].rawValue))
            #expect(change?.new == String(cars[1].rawValue))
        }
    }

    @Test func castingTheSameVoteAgainWritesNothing() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(1)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            let before = try h.auditRows().count
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func eachJudgeHasOneVotePerAward() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            for judge in judges {
                try h.engine.castVote(judge: judge, key: creativeWoodL1, entry: cars[0])
                try h.engine.castVote(judge: judge, key: patrioticWoodL1, entry: cars[1])
            }
            #expect(try h.voteRows().count == 6)
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[0], basis: .votes))
            #expect(h.result(patrioticWoodL1)?.status == .decided(winner: cars[1], basis: .votes))
        }
    }

    @Test func aVoteForACarOutsideTheGroupIsRefused() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let level2 = try h.cars(1, level: 2)
            let level1 = try h.cars(1)
            let open = EntryID(try h.addEntry(number: 700, class: .open))
            for car in [level2[0], open, EntryID(9_999)] {
                #expect(
                    throws: EngineError.entryNotEligibleForAward(car, creativeWoodL1)
                ) { try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: car) }
            }
            try h.engine.castVote(judge: judges[0], key: creativeWoodL2, entry: level2[0])
            #expect(try h.voteRows().count == 1)
            _ = level1
        }
    }

    @Test func aVoteForACarOfTheOtherBodyTypeIsRefused() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let printed = try h.engine.addEntry(
                details(body: .printed), carNumber: 50)
            _ = try h.cars(1)
            #expect(
                throws: EngineError.entryNotEligibleForAward(printed, creativeWoodL1)
            ) { try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: printed) }
        }
    }

    @Test func anUnknownJudgeOrAnAwardNotShownIsRefused() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(1)
            #expect(throws: EngineError.judgeNotFound(JudgeID(99))) {
                try h.engine.castVote(judge: JudgeID(99), key: creativeWoodL1, entry: cars[0])
            }
            let empty = AwardKey(
                award: .mostCreative, level: .only(LevelID(2)), bodyType: .only(.wood))
            #expect(throws: EngineError.awardNotFound(empty)) {
                try h.engine.castVote(judge: judges[0], key: empty, entry: cars[0])
            }
            let merged = AwardKey(award: .mostCreative, level: .all, bodyType: .all)
            #expect(throws: EngineError.awardNotFound(merged)) {
                try h.engine.castVote(judge: judges[0], key: merged, entry: cars[0])
            }
            #expect(try h.voteRows().isEmpty)
        }
    }

    @Test func mergedSettingsUseTheAllSentinelAndDrawFromEveryMergedCar() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.mergeLevels = true
                $0.mergeBodyTypes = true
            }
            let judges = try h.judges(3)
            let a = try h.cars(1, level: 1)[0]
            let b = try h.cars(1, level: 2)[0]
            let merged = AwardKey(award: .mostRealistic, level: .all, bodyType: .all)
            try h.engine.castVote(judge: judges[0], key: merged, entry: a)
            try h.engine.castVote(judge: judges[1], key: merged, entry: b)
            let rows = try h.voteRows()
            #expect(rows.allSatisfy { $0.levelID == .all && $0.bodyType == .all })
            #expect(h.result(merged)?.tally == [a: 1, b: 1])
            #expect(throws: EngineError.awardNotFound(creativeWoodL1)) {
                try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: a)
            }
        }
    }

    @Test func aWithdrawnOrRemovedOfficialCarCanStillBeVotedFor() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let withdrawn = EntryID(try h.addEntry(number: 1, withdrawn: true))
            let removed = EntryID(try h.addEntry(number: 2, removed: true))
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: withdrawn)
            try h.engine.castVote(judge: judges[1], key: creativeWoodL1, entry: removed)
            #expect(h.result(creativeWoodL1)?.tally == [withdrawn: 1, removed: 1])
            #expect(h.engine.snapshot.judging.report.ignoredVotes.isEmpty)
        }
    }

    @Test func aSingleEligibleCarStillNeedsEveryJudgesVote() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(1)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 2))
            try h.engine.castVote(judge: judges[1], key: creativeWoodL1, entry: cars[0])
            try h.engine.castVote(judge: judges[2], key: creativeWoodL1, entry: cars[0])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[0], basis: .votes))
        }
    }

    @Test func clearingAVoteDeletesItAndLogsIt() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(1)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.clearVote(judge: judges[0], key: creativeWoodL1)
            #expect(try h.voteRows().isEmpty)
            #expect(h.engine.snapshot.judging.votes.isEmpty)
            #expect(try h.rows("clear-vote").count == 1)
        }
    }

    @Test func clearingAVoteThatDoesNotExistWritesNothing() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            _ = try h.cars(1)
            let before = try h.auditRows().count
            try h.engine.clearVote(judge: judges[0], key: creativeWoodL1)
            #expect(try h.auditRows().count == before)
            #expect(throws: EngineError.judgeNotFound(JudgeID(99))) {
                try h.engine.clearVote(judge: JudgeID(99), key: creativeWoodL1)
            }
        }
    }

    @Test func aFlaggedVoteCanStillBeCleared() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let car = try h.cars(1)[0]
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: car)
            try h.engine.editEntry(car, details(level: 2))
            #expect(h.engine.snapshot.judging.report.ignoredVotes.count == 1)
            try h.engine.clearVote(judge: judges[0], key: creativeWoodL1)
            #expect(try h.voteRows().isEmpty)
            #expect(h.engine.snapshot.judging.report.ignoredVotes.isEmpty)
        }
    }
}

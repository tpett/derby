import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineJudgingRulingTests {
    @Test func theRaceJudgeDecidesATie() async throws {
        try await withEngine(now: at(4)) { h in
            let judges = try h.judges(3)
            let cars = try h.cars(3)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.castVote(judge: judges[1], key: creativeWoodL1, entry: cars[1])
            try h.engine.castVote(judge: judges[2], key: creativeWoodL1, entry: cars[2])
            #expect(h.result(creativeWoodL1)?.status == .tied(cars))
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[1], basis: .ruling))
            let rows = try h.rulingRows()
            #expect(rows.count == 1)
            #expect(rows[0].entryID == cars[1].rawValue)
            #expect(rows[0].levelID == .value(LevelID(1)))
            #expect(try h.rows("set-ruling").count == 1)
            #expect(h.engine.snapshot.judging.rulings == [AwardRuling(key: creativeWoodL1, entry: cars[1])])
        }
    }

    @Test func theRaceJudgeMayRuleOnAnAwardMissingVotes() async throws {
        try await withEngine { h in
            _ = try h.judges(3)
            let cars = try h.cars(2)
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 3))
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[0])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[0], basis: .ruling))
        }
    }

    @Test func aSecondRulingReplacesTheFirstAndLogsTheChange() async throws {
        try await withEngine { h in
            let cars = try h.cars(2)
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[0])
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            #expect(try h.rulingRows().map(\.entryID) == [cars[1].rawValue])
            let change = try h.rows("set-ruling").last
            #expect(change?.field == "entry_id")
            #expect(change?.old == String(cars[0].rawValue))
            #expect(change?.new == String(cars[1].rawValue))
        }
    }

    @Test func repeatingTheSameRulingWritesNothing() async throws {
        try await withEngine { h in
            let cars = try h.cars(1)
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[0])
            let before = try h.auditRows().count
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[0])
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func clearingARulingReturnsTheAwardToItsVotes() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(3)
            for (judge, car) in zip(judges, cars) {
                try h.engine.castVote(judge: judge, key: creativeWoodL1, entry: car)
            }
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            try h.engine.clearRuling(key: creativeWoodL1)
            #expect(try h.rulingRows().isEmpty)
            #expect(h.result(creativeWoodL1)?.status == .tied(cars))
            #expect(try h.rows("clear-ruling").count == 1)
        }
    }

    @Test func aRulingIsRefusedOnAnAwardTheVotesAlreadyDecided() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            for judge in judges {
                try h.engine.castVote(judge: judge, key: creativeWoodL1, entry: cars[0])
            }
            let before = try h.auditRows().count
            let expected = EngineError.awardAlreadyDecided(creativeWoodL1, winner: cars[0])
            #expect(throws: expected) { try h.engine.setRuling(key: creativeWoodL1, entry: cars[1]) }
            #expect(throws: expected) { try h.engine.setRuling(key: creativeWoodL1, entry: cars[0]) }
            #expect(throws: expected) {
                try h.engine.recordWinner(key: creativeWoodL1, entry: cars[1])
            }
            #expect(try h.rulingRows().isEmpty)
            #expect(try h.auditRows().count == before)
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[0], basis: .votes))
        }
    }

    @Test func aRulingIsRefusedOnceVotesDecideAnAwardThatAlreadyHasOne() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            for judge in judges {
                try h.engine.castVote(judge: judge, key: creativeWoodL1, entry: cars[0])
            }
            #expect(throws: EngineError.awardAlreadyDecided(creativeWoodL1, winner: cars[0])) {
                try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            }
            try h.engine.clearRuling(key: creativeWoodL1)
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[0], basis: .votes))
        }
    }

    @Test func aRulingMayReplaceAnEarlierRulingWhileVotesDoNotDecide() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[0])
            try h.engine.setRuling(key: creativeWoodL1, entry: cars[1])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[1], basis: .ruling))
        }
    }

    @Test func clearingWhenThereIsNoRulingWritesNothing() async throws {
        try await withEngine { h in
            _ = try h.cars(1)
            let before = try h.auditRows().count
            try h.engine.clearRuling(key: creativeWoodL1)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func aRulingForAnIneligibleCarOrAwardIsRefused() async throws {
        try await withEngine { h in
            let level2 = try h.cars(1, level: 2)[0]
            let level1 = try h.cars(1)[0]
            let open = EntryID(try h.addEntry(number: 700, class: .open))
            for car in [level2, open, EntryID(9_999)] {
                #expect(throws: EngineError.entryNotEligibleForAward(car, creativeWoodL1)) {
                    try h.engine.setRuling(key: creativeWoodL1, entry: car)
                }
                #expect(throws: EngineError.entryNotEligibleForAward(car, creativeWoodL1)) {
                    try h.engine.recordWinner(key: creativeWoodL1, entry: car)
                }
            }
            let hidden = AwardKey(
                award: .mostCreative, level: .only(LevelID(3)), bodyType: .only(.wood))
            #expect(throws: EngineError.awardNotFound(hidden)) {
                try h.engine.setRuling(key: hidden, entry: level1)
            }
            #expect(try h.rulingRows().isEmpty)
        }
    }

    @Test func aDirectWinnerNeedsNoVotesAndNoJudges() async throws {
        try await withEngine { h in
            let cars = try h.cars(2)
            try h.engine.recordWinner(key: creativeWoodL1, entry: cars[1])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[1], basis: .ruling))
            #expect(try h.voteRows().isEmpty)
            #expect(try h.rows("record-winner").count == 1)
        }
    }

    @Test func aDirectWinnerCanBeClearedBackToPartialVotes() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.recordWinner(key: creativeWoodL1, entry: cars[1])
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: cars[1], basis: .ruling))
            try h.engine.clearRuling(key: creativeWoodL1)
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 2))
        }
    }

    @Test func aRulingForACarThatLeftTheGroupIsIgnoredButCanBeCleared() async throws {
        try await withEngine { h in
            let car = try h.cars(1)[0]
            try h.engine.setRuling(key: creativeWoodL1, entry: car)
            try h.engine.editEntry(car, details(level: 2))
            #expect(h.engine.snapshot.judging.report.ignoredRulings.count == 1)
            try h.engine.clearRuling(key: creativeWoodL1)
            #expect(try h.rulingRows().isEmpty)
            #expect(h.engine.snapshot.judging.report.ignoredRulings.isEmpty)
        }
    }

    @Test func aRulingHoldsForAWithdrawnOrRemovedOfficialCar() async throws {
        try await withEngine { h in
            let car = try h.cars(1)[0]
            try h.engine.setRuling(key: creativeWoodL1, entry: car)
            try h.engine.withdraw(car)
            try h.engine.remove(car, reason: nil)
            #expect(h.result(creativeWoodL1)?.status == .decided(winner: car, basis: .ruling))
        }
    }

    @Test func mergedAwardsStoreTheAllSentinelInRulings() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.mergeLevels = true
                $0.mergeBodyTypes = true
            }
            let car = try h.cars(1)[0]
            let merged = AwardKey(award: .mostPatriotic, level: .all, bodyType: .all)
            try h.engine.setRuling(key: merged, entry: car)
            let row = try h.rulingRows()[0]
            #expect(row.levelID == .all)
            #expect(row.bodyType == .all)
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineJudgingFlagTests {
    private func seeded(_ h: EngineHarness) throws -> (JudgeID, EntryID, EntryID) {
        let judges = try h.judges(3)
        let cars = try h.cars(2)
        try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
        return (judges[0], cars[0], cars[1])
    }

    @Test func movingTheCarToAnotherLevelFlagsTheVoteAndKeepsTheRow() async throws {
        try await withEngine { h in
            let (judge, car, _) = try seeded(h)
            try h.engine.editEntry(car, details(level: 2))
            let flagged = h.engine.snapshot.judging.report.ignoredVotes
            #expect(
                flagged == [
                    IgnoredVote(
                        vote: Vote(judge: judge, key: creativeWoodL1, entry: car),
                        reason: .carNotEligible)
                ])
            #expect(h.result(creativeWoodL1)?.tally.isEmpty == true)
            #expect(try h.voteRows().count == 1)
        }
    }

    @Test func changingTheBodyTypeFlagsTheVote() async throws {
        try await withEngine { h in
            let (_, car, _) = try seeded(h)
            try h.engine.editEntry(car, details(body: .printed))
            #expect(h.engine.snapshot.judging.report.ignoredVotes.map(\.reason) == [.carNotEligible])
        }
    }

    @Test func movingTheCarToOpenFlagsTheVote() async throws {
        try await withEngine { h in
            let (_, car, _) = try seeded(h)
            try h.engine.moveToOpen(car)
            #expect(h.engine.snapshot.judging.report.ignoredVotes.map(\.reason) == [.carNotEligible])
        }
    }

    @Test func withdrawingOrRemovingAnOfficialCarKeepsTheVoteCounting() async throws {
        try await withEngine { h in
            let (_, car, _) = try seeded(h)
            try h.engine.withdraw(car)
            #expect(h.engine.snapshot.judging.report.ignoredVotes.isEmpty)
            try h.engine.remove(car, reason: nil)
            #expect(h.engine.snapshot.judging.report.ignoredVotes.isEmpty)
            #expect(h.result(creativeWoodL1)?.tally == [car: 1])
        }
    }

    @Test func movingTheCarBackUnflagsTheVote() async throws {
        try await withEngine { h in
            let (_, car, _) = try seeded(h)
            try h.engine.editEntry(car, details(level: 2))
            try h.engine.editEntry(car, details(level: 1))
            #expect(h.engine.snapshot.judging.report.ignoredVotes.isEmpty)
            #expect(h.result(creativeWoodL1)?.tally == [car: 1])
        }
    }

    @Test func turningOffAMergeFlagsVotesForTheMergedAward() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.mergeLevels = true }
            let judges = try h.judges(3)
            let car = try h.cars(1)[0]
            let merged = AwardKey(award: .mostCreative, level: .all, bodyType: .only(.wood))
            try h.engine.castVote(judge: judges[0], key: merged, entry: car)
            try h.engine.updateSettings { $0.mergeLevels = false }
            #expect(
                h.engine.snapshot.judging.report.ignoredVotes.map(\.reason) == [.noSuchAward])
        }
    }
}

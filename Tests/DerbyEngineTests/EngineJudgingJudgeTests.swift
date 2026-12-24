import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineJudgingJudgeTests {
    @Test func addingJudgesAppendsInOrderAndLogsEachRow() async throws {
        try await withEngine(now: at(77)) { h in
            let a = try h.engine.addJudge("  Ada Example ")
            let b = try h.engine.addJudge("Ben Example")
            #expect(a != b)
            #expect(try h.judgeRows().map(\.name) == ["Ada Example", "Ben Example"])
            #expect(try h.judgeRows().map(\.sortOrder) == [0, 1])
            #expect(h.engine.snapshot.judging.judges.map(\.name) == ["Ada Example", "Ben Example"])
            #expect(h.engine.snapshot.judging.judges.map(\.id) == [a, b])
            let rows = try h.rows("add-judge")
            #expect(rows.count == 2)
            #expect(rows.allSatisfy { $0.entity == "judge" && $0.at == at(77) })
        }
    }

    @Test func aBlankJudgeNameIsRefusedAndWritesNothing() async throws {
        try await withEngine { h in
            for name in ["", "   ", "\n\t"] {
                #expect(throws: EngineError.judgeNameRequired) { try h.engine.addJudge(name) }
            }
            #expect(try h.judgeRows().isEmpty)
            #expect(try h.rows("add-judge").isEmpty)
        }
    }

    @Test func fewerThanThreeJudgesIsFlaggedNotBlocked() async throws {
        try await withEngine { h in
            _ = try h.cars(1)
            _ = try h.judges(2)
            #expect(h.engine.snapshot.judging.report.hasTooFewJudges)
            _ = try h.engine.addJudge("Third")
            #expect(!h.engine.snapshot.judging.report.hasTooFewJudges)
        }
    }

    @Test func removingAJudgeWithoutVotesRemovesAtOnce() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let outcome = try h.engine.removeJudge(judges[1])
            #expect(outcome == .removed)
            #expect(try h.judgeRows().map(\.id) == [judges[0].rawValue, judges[2].rawValue])
            #expect(try h.rows("remove-judge").count == 1)
        }
    }

    @Test func removingAJudgeWhoHasVotedAsksFirstAndWritesNothing() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.castVote(judge: judges[0], key: patrioticWoodL1, entry: cars[1])
            let before = try h.auditRows().count
            let outcome = try h.engine.removeJudge(judges[0])
            guard case .needsConfirmation(let proposal) = outcome else {
                Issue.record("expected a proposal")
                return
            }
            #expect(proposal.judge.id == judges[0])
            #expect(proposal.voteCount == 2)
            #expect(try h.judgeRows().count == 3)
            #expect(try h.voteRows().count == 2)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func confirmingDeletesTheJudgeAndOnlyThatJudgesVotesInOneGroup() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.castVote(judge: judges[0], key: patrioticWoodL1, entry: cars[1])
            try h.engine.castVote(judge: judges[1], key: creativeWoodL1, entry: cars[1])
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[0])
            else {
                Issue.record("expected a proposal")
                return
            }
            try h.engine.confirm(proposal)
            #expect(try h.judgeRows().map(\.id) == [judges[1].rawValue, judges[2].rawValue])
            let remaining = try h.voteRows()
            #expect(remaining.count == 1)
            #expect(remaining[0].judgeID == judges[1].rawValue)
            let rows = try h.rows("remove-judge")
            #expect(rows.count == 3)
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.map(\.entity).sorted() == ["judge", "vote", "vote"])
            #expect(h.engine.snapshot.judging.judges.count == 2)
            #expect(h.engine.snapshot.judging.votes.count == 1)
        }
    }

    @Test func aProposalGoesStaleWhenTheJudgeVotedAgainBeforeConfirming() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[0])
            else {
                Issue.record("expected a proposal")
                return
            }
            try h.engine.castVote(judge: judges[0], key: patrioticWoodL1, entry: cars[1])
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.judgeRows().count == 3)
            #expect(try h.voteRows().count == 2)
        }
    }

    @Test func aProposalGoesStaleWhenTheVotedCarChanged() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[0])
            else {
                Issue.record("expected a proposal")
                return
            }
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[1])
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.judgeRows().count == 3)
        }
    }

    @Test func confirmingForAJudgeAlreadyRemovedIsStale() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(1)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[0])
            else {
                Issue.record("expected a proposal")
                return
            }
            try h.engine.confirm(proposal)
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
        }
    }

    @Test func aFlaggedVoteStillCountsAsHavingVoted() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            try h.engine.castVote(judge: judges[0], key: creativeWoodL1, entry: cars[0])
            try h.engine.remove(cars[0], reason: nil)
            try h.engine.editEntry(
                cars[0], details(level: 2))
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[0])
            else {
                Issue.record("expected a proposal")
                return
            }
            #expect(proposal.voteCount == 1)
        }
    }

    @Test func removingAnUnknownJudgeIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.judgeNotFound(JudgeID(42))) {
                try h.engine.removeJudge(JudgeID(42))
            }
        }
    }

    @Test func removingAJudgeWhoVotedLeavesTheAwardWaitingOnTheRemainingJudges() async throws {
        try await withEngine { h in
            let judges = try h.judges(3)
            let cars = try h.cars(2)
            for judge in judges[0...1] {
                try h.engine.castVote(judge: judge, key: creativeWoodL1, entry: cars[0])
            }
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 1))
            guard case .needsConfirmation(let proposal) = try h.engine.removeJudge(judges[1])
            else {
                Issue.record("expected a proposal")
                return
            }
            try h.engine.confirm(proposal)
            #expect(h.result(creativeWoodL1)?.status == .awaitingVotes(missingJudges: 1))
            #expect(h.result(creativeWoodL1)?.tally == [cars[0]: 1])
        }
    }
}

import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsPrompt")
struct EngineCorrectionsPromptTests {
    private func pending(_ h: EngineHarness, status: HeatStatus = .staged, jumped lane: Int = 2)
        throws -> SeededHeat
    {
        try h.seedHeat(status, results: [lane: .jumped], acceptedAt: nil)
    }

    @Test func aFirstJumpedRailBeforeAcceptanceOffersToDiscardAndRetryTheSameHeat() async throws {
        try await withEngine { h in
            let heat = try pending(h)
            let proposals = try h.engine.runPrompts(heat: heat.id)
            #expect(proposals.map(\.prompt.lane) == [2])
            #expect(proposals.map(\.prompt.entry) == [EntryID(heat.entries[2]!)])
            #expect(proposals.map(\.prompt.action) == [.rerunHeat(.discardPending(heatID: heat.id))])
            let start = try h.storedUnaccepted(heat)
            let outcome = try h.engine.confirm(proposals[0])
            #expect(outcome == RunPromptOutcome(removed: nil, rerun: .discardedPending))
            #expect(try h.status(heat) == .staged)
            #expect(try h.reconstructedDeletions(command: "confirm-run-prompt") == start)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func anInPlayHeatIsAbortedBackToStaged(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try pending(h, status: status)
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            #expect(proposal.prompt.action == .rerunHeat(.abort(heatID: heat.id)))
            #expect(try h.engine.confirm(proposal).rerun == .aborted)
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat).isEmpty)
        }
    }

    @Test func aFirstJumpedRailAfterAcceptanceBuildsAOneOffRerunAndKeepsTheJumpedRun() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [3: .jumped])
            let runs = try h.runs(heat)
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            guard case .rerunHeat(.oneOff(let planned)) = proposal.prompt.action else {
                Issue.record("\(proposal.prompt.action)")
                return
            }
            #expect(planned.counts && planned.kind == .oneOff)
            let outcome = try h.engine.confirm(proposal)
            guard case .newHeat(let id) = outcome.rerun else {
                Issue.record("\(outcome)")
                return
            }
            #expect(try h.laneRow(id) == [1, 2, 3, 4].map { heat.entries[$0] })
            #expect(try h.runs(heat) == runs)
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func theRerunKeepsTheRunOffFlagsOfARunOffHeat() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(stage: .runoff, counts: false, results: [1: .jumped])
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            guard case .newHeat(let id) = try h.engine.confirm(proposal).rerun else {
                Issue.record("no new heat")
                return
            }
            let record = try h.heatRecord(id)
            #expect(record.stage == .runoff && !record.counts)
        }
    }

    @Test func onceTheRerunIsAcceptedTheReplacedJumpedRailNoLongerPrompts() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [3: .jumped], acceptedAt: 10)
            _ = try h.seedHeat(sequence: 2, cars: heat.entries, kind: .oneOff, acceptedAt: 20)
            #expect(try h.engine.runPrompts(heat: heat.id).isEmpty)
        }
    }

    @Test func aSecondJumpedRailOffersToRemoveTheCarAndRerunTheOthers() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(results: [2: .jumped], acceptedAt: 10)
            var cars = first.entries
            cars[1] = try h.addEntry(number: 90)
            let second = try h.seedHeat(
                sequence: 2, cars: cars, kind: .oneOff, results: [2: .jumped], acceptedAt: 20)
            let car = EntryID(first.entries[2]!)
            let proposal = try #require(try h.engine.runPrompts(heat: second.id).first)
            guard case .removeCarAndRerunOthers(let removed, let planned?) = proposal.prompt.action else {
                Issue.record("\(proposal.prompt.action)")
                return
            }
            #expect(removed == car)
            #expect(planned.lanes.map { $0?.rawValue } == [cars[1], nil, cars[3], cars[4]])
            let outcome = try h.engine.confirm(proposal)
            #expect(outcome.removed == car)
            guard case .newHeat(let id) = outcome.rerun else {
                Issue.record("\(outcome)")
                return
            }
            #expect(try h.laneRow(id) == [cars[1], nil, cars[3], cars[4]])
            let record = try h.entryRecord(car.rawValue)
            #expect(record.removedAt != nil)
            #expect(try h.rows("confirm-run-prompt").contains { $0.entity == "entry" && $0.field == "removed_reason" })
        }
    }

    @Test func aSecondJumpedRailByTheOnlyCarJustRemovesIt() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(lanes: [1], results: [1: .jumped], acceptedAt: 10)
            let second = try h.seedHeat(
                sequence: 2, cars: first.entries, kind: .oneOff, results: [1: .jumped], acceptedAt: 20)
            let proposal = try #require(try h.engine.runPrompts(heat: second.id).first)
            #expect(
                proposal.prompt.action
                    == .removeCarAndRerunOthers(remove: EntryID(first.entries[1]!), rerun: nil))
            let outcome = try h.engine.confirm(proposal)
            #expect(outcome.rerun == nil)
            #expect(try h.rowCount("heat") == 2)
        }
    }

    @Test func aJumpedRailThatWasRetriedBeforeAcceptanceStillCountsTowardsTheSecond() async throws {
        try await withEngine { h in
            let heat = try pending(h)
            try h.engine.confirm(try #require(try h.engine.runPrompts(heat: heat.id).first))
            try h.seedPending(heat, [1: 3_100_000, 3: 3_300_000, 4: 3_400_000])
            try h.store.database.write { db in
                var run = RunRecord(
                    heatID: Int64(heat.id), attempt: 2, lane: 2, entryID: heat.entries[2]!,
                    timeUs: nil, outcome: .jumpedRail, source: .timer, acceptedAt: nil)
                try run.insert(db)
            }
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            #expect(proposal.prompt.entry == EntryID(heat.entries[2]!))
            guard case .removeCarAndRerunOthers(let removed, _) = proposal.prompt.action else {
                Issue.record("\(proposal.prompt.action)")
                return
            }
            #expect(removed == EntryID(heat.entries[2]!))
        }
    }

    @Test func removingBeforeAcceptanceBuildsTheOneOffTheDocsDescribe() async throws {
        try await withEngine { h in
            let heat = try pending(h)
            try h.engine.confirm(try #require(try h.engine.runPrompts(heat: heat.id).first))
            try h.store.database.write { db in
                for lane in 1...4 {
                    var run = RunRecord(
                        heatID: Int64(heat.id), attempt: 2, lane: lane, entryID: heat.entries[lane]!,
                        timeUs: lane == 2 ? nil : 3_000_000, outcome: lane == 2 ? .jumpedRail : .finished,
                        source: .timer, acceptedAt: nil)
                    try run.insert(db)
                }
            }
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            let outcome = try h.engine.confirm(proposal)
            #expect(outcome.removed == EntryID(heat.entries[2]!))
            guard case .newHeat(let id) = outcome.rerun else {
                Issue.record("\(String(describing: outcome.rerun))")
                return
            }
            let others = [1, 2, 3, 4].map { $0 == 2 ? nil : heat.entries[$0] }
            #expect(try h.laneRow(id) == others)
            #expect(try h.rowCount("heat") == 2)
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat).count == 4)
        }
    }

    @Test(arguments: [true, false])
    func aDisabledCarOffersRemovalOnlyAndLeavesTheResultInPlace(accepted: Bool) async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(
                accepted ? .done : .staged, results: [4: .disabled], acceptedAt: accepted ? 10 : nil)
            let runs = try h.runs(heat)
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            #expect(proposal.prompt.action == .removeCar)
            let outcome = try h.engine.confirm(proposal)
            #expect(outcome == RunPromptOutcome(removed: EntryID(heat.entries[4]!), rerun: nil))
            #expect(try h.entryRecord(heat.entries[4]!).removedAt != nil)
            #expect(try h.runs(heat) == runs)
            #expect(try h.engine.runPrompts(heat: heat.id).isEmpty)
        }
    }

    @Test func everyLaneThatNeedsAPromptGetsOneInLaneOrder() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [3: .disabled, 1: .jumped])
            let prompts = try h.engine.runPrompts(heat: heat.id).map(\.prompt.lane)
            #expect(prompts == [1, 3])
        }
    }

    @Test func aWithdrawnCarGetsNoPrompt() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [2: .disabled])
            try h.engine.withdraw(EntryID(heat.entries[2]!))
            #expect(try h.engine.runPrompts(heat: heat.id).isEmpty)
        }
    }

    @Test func aCleanResultNeedsNoPrompt() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [1: LaneSeed(outcome: .dnf, timeUs: nil)])
            #expect(try h.engine.runPrompts(heat: heat.id).isEmpty)
        }
    }

    @Test(arguments: [HeatStatus.queued, .voided])
    func aHeatWithNoResultHasNothingToReview(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.correctionRefused(.noResultToReview(status))) {
                try h.engine.runPrompts(heat: heat.id)
            }
        }
    }

    @Test func aStagedHeatWithoutAResultHasNothingToReview() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            #expect(throws: EngineError.correctionRefused(.noResultToReview(.staged))) {
                try h.engine.runPrompts(heat: heat.id)
            }
        }
    }

    @Test func aProposalGoesStaleWhenTheResultIsAcceptedFirst() async throws {
        try await withEngine { h in
            let heat = try pending(h)
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.auditRows().count == audit)
            #expect(try h.runs(heat).count == 4)
        }
    }

    @Test func aProposalGoesStaleWhenTheCarChangedBeforeApproval() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [4: .disabled])
            let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
            try h.engine.editEntry(
                EntryID(heat.entries[4]!), details(racer: "Renamed"))
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.entryRecord(heat.entries[4]!).removedAt == nil)
        }
    }

    @Test func confirmingOneProposalMakesTheOthersFromTheSameResultStale() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [1: .disabled, 2: .disabled])
            let proposals = try h.engine.runPrompts(heat: heat.id)
            try h.engine.confirm(proposals[0])
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposals[1]) }
            let fresh = try h.engine.runPrompts(heat: heat.id)
            #expect(fresh.map(\.prompt.lane) == [2])
            try h.engine.confirm(fresh[0])
        }
    }

    @Test func aFailureAfterTheRemovalRollsBackTheCarTheHeatsAndTheAudit() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(results: [2: .jumped], acceptedAt: 10)
            let second = try h.seedHeat(
                sequence: 2, cars: first.entries, kind: .oneOff, results: [2: .jumped], acceptedAt: 20)
            let later = try h.raceHeat(.queued, sequence: 3)
            let proposal = try #require(try h.engine.runPrompts(heat: second.id).first)
            try h.store.database.write {
                try $0.execute(
                    sql: "CREATE TRIGGER refuse_heat BEFORE INSERT ON heat BEGIN SELECT RAISE(ABORT, 'refused'); END"
                )
            }
            let audit = try h.auditRows().count
            let heats = try h.storedHeats()
            #expect(throws: (any Error).self) { try h.engine.confirm(proposal) }
            #expect(try h.entryRecord(first.entries[2]!).removedAt == nil)
            #expect(try h.entryRecord(first.entries[2]!).removedReason == nil)
            #expect(try h.storedHeats() == heats)
            #expect(try h.heatRecord(later.id).sequence == 3)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func theConfirmationIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(results: [2: .jumped], acceptedAt: 10)
            let second = try h.seedHeat(
                sequence: 2, cars: first.entries, kind: .oneOff, results: [2: .jumped], acceptedAt: 20)
            let proposal = try #require(try h.engine.runPrompts(heat: second.id).first)
            let start = try h.auditRows().count
            try h.engine.confirm(proposal)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["confirm-run-prompt"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.contains { $0.entity == "entry" })
            #expect(rows.contains { $0.entity == "heat" })
        }
    }
}

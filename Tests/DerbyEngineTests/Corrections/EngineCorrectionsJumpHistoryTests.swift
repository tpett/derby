import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsJumpHistory")
struct EngineCorrectionsJumpHistoryTests {
    private func jumpAgain(_ h: EngineHarness, _ heat: SeededHeat, lane: Int = 2) throws {
        try h.store.database.write { db in
            let attempt =
                try Int.fetchOne(
                    db, sql: "SELECT COALESCE(MAX(attempt), 0) + 1 FROM run WHERE heat_id = ?",
                    arguments: [heat.id]) ?? 1
            for each in heat.entries.keys.sorted() {
                var run = RunRecord(
                    heatID: Int64(heat.id), attempt: attempt, lane: each, entryID: heat.entries[each]!,
                    timeUs: each == lane ? nil : 3_000_000,
                    outcome: each == lane ? .jumpedRail : .finished, source: .timer, acceptedAt: nil)
                try run.insert(db)
            }
        }
    }

    private func isSecond(_ h: EngineHarness, _ heat: SeededHeat) throws -> Bool {
        let proposal = try #require(try h.engine.runPrompts(heat: heat.id).first)
        if case .removeCarAndRerunOthers = proposal.prompt.action { return true }
        return false
    }

    @Test func anOrdinaryRerunDoesNotForgetAJumpedRail() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.armed, results: [2: .jumped], acceptedAt: nil)
            #expect(try h.engine.rerunHeat(heat.id) == .aborted)
            try jumpAgain(h, heat)
            #expect(try isSecond(h, heat))
        }
    }

    @Test func abortingAndDiscardingKeepTheCount() async throws {
        try await withEngine { h in
            let armed = try h.seedHeat(.armed, results: [2: .jumped], acceptedAt: nil)
            try h.engine.abort(heat: armed.id)
            try jumpAgain(h, armed)
            #expect(try isSecond(h, armed))

            let staged = try h.seedHeat(.staged, sequence: 2, results: [2: .jumped], acceptedAt: nil)
            try h.engine.discardPending(heat: staged.id)
            try jumpAgain(h, staged)
            #expect(try isSecond(h, staged))
        }
    }

    @Test func theCountSurvivesReopeningTheEvent() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.staged, results: [2: .jumped], acceptedAt: nil)
            try h.engine.discardPending(heat: heat.id)
            try jumpAgain(h, heat)
            try h.store.close()
            let reopened = try EventStore.open(at: h.store.folder)
            defer { try? reopened.close() }
            let engine = try RaceEngine(store: reopened, clock: { at(6_000) })
            let proposal = try #require(try engine.runPrompts(heat: heat.id).first)
            guard case .removeCarAndRerunOthers = proposal.prompt.action else {
                Issue.record("\(proposal.prompt.action)")
                return
            }
        }
    }

    @Test func replacingATypedResultIsNotARetry() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.staged, results: [:], acceptedAt: nil, withRuns: false)
            let jumped = typed(
                [1: "3.1", 3: "3.3", 4: "3.4"], outcomes: [2: .jumpedRail])
            try h.engine.saveTypedResult(heat: heat.id, typed: jumped)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            try h.engine.saveTypedResult(heat: heat.id, typed: jumped)
            #expect(try !isSecond(h, heat))
        }
    }

    @Test func aJumpedRailOfAnotherCarDoesNotCount() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.staged, results: [2: .jumped], acceptedAt: nil)
            try h.engine.discardPending(heat: heat.id)
            try jumpAgain(h, heat, lane: 3)
            #expect(try !isSecond(h, heat))
        }
    }
}

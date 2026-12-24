import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopDiscardDraft")
struct EngineRaceLoopDiscardDraftTests {
    private func jumpedDraft(_ h: EngineHarness, _ status: HeatStatus = .staged) throws -> SeededHeat {
        let heat = try h.raceHeat(status)
        try h.engine.saveTypedResult(
            heat: heat.id, typed: typed([1: "3.1", 3: "3.3", 4: "3.4"], outcomes: [2: .jumpedRail]))
        return heat
    }

    private func strikes(_ h: EngineHarness, _ heat: SeededHeat) throws -> Int {
        let id = try #require(heat.entries[2])
        return try #require(try h.store.loadEntryRecords().first { $0.id == id }).discardedJumpedRails
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func discardingADraftDeletesItWithoutAStrikeOrAStatusChange(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try jumpedDraft(h, status)
            try h.engine.discardDraft(heat: heat.id)
            #expect(try h.runs(heat).isEmpty)
            #expect(try h.status(heat) == status)
            #expect(try strikes(h, heat) == 0)
        }
    }

    @Test func theDeletedRunsAreAuditedWithTheirFullIdentity() async throws {
        try await withEngine { h in
            let heat = try jumpedDraft(h)
            let expected = try h.storedUnaccepted(heat)
            try h.engine.discardDraft(heat: heat.id)
            let rows = try h.auditRows(command: "discard-draft")
            #expect(rows.map(\.entity) == ["run", "run", "run", "run"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(try h.reconstructedDeletions(command: "discard-draft") == expected)
        }
    }

    @Test func aTimerResultIsNotADraftAndStaysSaved() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, standardTimes)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.pendingResultNotADraft(heat: heat.id)) {
                try h.engine.discardDraft(heat: heat.id)
            }
            #expect(try h.runs(heat).count == 4)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aHeatWithNothingSavedIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            #expect(throws: EngineError.heatRefused(.noPendingResult)) {
                try h.engine.discardDraft(heat: heat.id)
            }
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(999)) { try h.engine.discardDraft(heat: 999) }
        }
    }

    @Test func discardingARealAttemptStillCountsTheJumpedRail() async throws {
        try await withEngine { h in
            let heat = try jumpedDraft(h)
            try h.engine.discardPending(heat: heat.id)
            #expect(try strikes(h, heat) == 1)
        }
    }

    @Test func acceptedRunsOfTheHeatAreLeftAlone() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.addRun(entryID: heat.entries[1]!, heat: Int64(heat.id), attempt: 1, accepted: true)
            try h.engine.saveTypedResult(heat: heat.id, typed: typed([2: "3.2"]))
            try h.engine.discardDraft(heat: heat.id)
            #expect(try h.runs(heat).map(\.lane) == [1])
        }
    }
}

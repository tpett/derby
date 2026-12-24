import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopAuditHistory")
struct EngineRaceLoopAuditHistoryTests {
    private let mixed: [Int: Int?] = [1: 3_100_000, 2: nil, 3: 3_300_000, 4: 3_400_000]

    @Test func discardingLeavesTheWholeResultInTheAuditRows() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, mixed)
            let before = try h.storedUnaccepted(heat)
            try h.engine.discardPending(heat: heat.id)
            #expect(try h.reconstructedDeletions(command: "discard-pending") == before)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func abortingLeavesTheWholeResultInTheAuditRows(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, mixed)
            let before = try h.storedUnaccepted(heat)
            try h.engine.abort(heat: heat.id)
            #expect(try h.reconstructedDeletions(command: "abort-heat") == before)
        }
    }

    @Test func replacingAPendingResultWithTypedTimesKeepsTheReplacedOne() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, mixed)
            let before = try h.storedUnaccepted(heat)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            #expect(try h.reconstructedDeletions(command: "accept-heat") == before)
        }
    }

    @Test func droppingAWithdrawnCarsResultOnAcceptanceKeepsIt() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            let dropped = try h.storedUnaccepted(heat).filter { $0.lane == 2 }
            try h.retire(heat.entries[2]!, removed: false)
            try h.engine.acceptPending(heat: heat.id)
            #expect(try h.reconstructedDeletions(command: "accept-heat") == dropped)
        }
    }

    @Test func aTimerResultAcceptedAsRecordedDeletesNothing() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            try h.engine.acceptPending(heat: heat.id)
            #expect(try h.reconstructedDeletions(command: "accept-heat").isEmpty)
        }
    }
}

@MainActor
@Suite("EngineRaceLoopAcceptPendingEmpty")
struct EngineRaceLoopAcceptPendingEmptyTests {
    @Test func aResultWhoseCarsAreAllGoneCannotBeAcceptedAndChangesNothing() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1, 2])
            try h.seedPending(heat, [1: 3_100_000, 2: 3_200_000])
            try h.retire(heat.entries[1]!, removed: false)
            try h.retire(heat.entries[2]!, removed: true)
            let runs = try h.runs(heat)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.emptyHeat) { try h.engine.acceptPending(heat: heat.id) }
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat) == runs)
            #expect(try h.auditRows().count == audit)
        }
    }
}

@MainActor
@Suite("EngineRaceLoopRebuildAudit")
struct EngineRaceLoopRebuildAuditTests {
    @Test func rebuildingAfterASavedResultKeepsTheDeletedRunsInTheAuditRows() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let first = try #require(h.engine.snapshot.schedule.heats.first)
            try await h.engine.stageHeat(first.id)
            try h.engine.saveTypedResult(heat: first.id, typed: fourTyped)
            let saved = try h.runs(heat: Int64(first.id)).map(AuditedRun.init)
            #expect(saved.count == 4)
            try h.engine.unstage(heat: first.id)
            try h.engine.buildSchedule(seed: 2)
            #expect(try h.reconstructedDeletions(command: "build-schedule") == saved)
        }
    }
}

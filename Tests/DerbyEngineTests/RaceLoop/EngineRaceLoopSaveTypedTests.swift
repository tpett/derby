import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopSaveTyped")
struct EngineRaceLoopSaveTypedTests {
    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func typedTimesAreSavedAsAPendingResultAndTheHeatStaysPut(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            let runs = try h.runs(heat)
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            #expect(runs.map(\.entryID) == (1...4).map { heat.entries[$0]! })
            #expect(runs.allSatisfy { $0.acceptedAt == nil && $0.source == .manual })
            #expect(try h.status(heat) == status)
            #expect(!h.engine.snapshot.racingStarted)
        }
    }

    @Test func savingIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            let rows = try h.auditRows(command: "save-typed-result")
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "run" }.count == 4)
        }
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func aHeatNotInPlayCannotSaveTypedTimes(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            let before = try h.auditRows().count
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            }
            #expect(try h.runs(heat).isEmpty)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func badTimesWriteNothingAndKeepTheEarlierPendingResult() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            let before = try h.runs(heat)
            #expect(throws: EngineError.invalidLaneResult(lane: 2, .invalidTime)) {
                try h.engine.saveTypedResult(
                    heat: heat.id, typed: typed([1: "3.1", 2: "x", 3: "3.3", 4: "3.4"]))
            }
            #expect(try h.runs(heat) == before)
        }
    }

    @Test func aSecondSaveReplacesTheFirstAndKeepsItInTheAuditRows() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            let first = try h.storedUnaccepted(heat)
            try h.engine.saveTypedResult(
                heat: heat.id, typed: typed([1: "2.1", 2: "2.2", 3: "2.3", 4: "2.4"]))
            #expect(try h.runs(heat).map(\.timeUs) == [2_100_000, 2_200_000, 2_300_000, 2_400_000])
            #expect(try h.reconstructedDeletions(command: "save-typed-result") == first)
        }
    }

    @Test func aSavedResultIsAcceptedAsRecordedAndStaysManual() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            try h.engine.acceptPending(heat: heat.id)
            #expect(try h.runs(heat).allSatisfy { $0.acceptedAt != nil && $0.source == .manual })
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func aSavedResultCanBeDiscarded() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            try h.engine.discardPending(heat: heat.id)
            #expect(try h.runs(heat).isEmpty)
        }
    }

    @Test func aSavedResultBlocksArming() async throws {
        try await withTimerRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            try rig.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            await #expect(throws: EngineError.pendingResultExists(heat: heat.id)) {
                try await rig.engine.arm(heat: heat.id)
            }
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func aSavedResultSurvivesReopenAndIsAcceptedFromStaged(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            let folder = h.store.folder
            try h.store.close()
            let store = try EventStore.open(at: folder)
            defer { try? store.close() }
            let engine = try RaceEngine(store: store, clock: { at(9_000) })
            #expect(try store.loadRunRecords().count == 4)
            #expect(try store.heatRecord(id: Int64(heat.id))?.status == .staged)
            try engine.acceptPending(heat: heat.id)
            #expect(try store.heatRecord(id: Int64(heat.id))?.status == .done)
        }
    }

    @Test func savingPublishesNoDisplayEventAndStartsNoBackup() async throws {
        try await withEngine { h in
            h.engine.backupAction = { _ in throw EngineError.noRunningHeat }
            let heat = try h.raceHeat(.staged)
            try h.engine.saveTypedResult(heat: heat.id, typed: fourTyped)
            await h.engine.waitForBackups()
            #expect(h.engine.displayEvent == nil)
            #expect(h.engine.backupFailure == nil)
        }
    }
}

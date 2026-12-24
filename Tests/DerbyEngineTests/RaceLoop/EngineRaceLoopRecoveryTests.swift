import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopRecovery")
struct EngineRaceLoopRecoveryTests {
    private func reopen(_ h: EngineHarness, now: Int64 = 9_000) throws -> (RaceEngine, EventStore) {
        let folder = h.store.folder
        try h.store.close()
        let store = try EventStore.open(at: folder)
        return (try RaceEngine(store: store, clock: { at(now) }), store)
    }

    @Test(arguments: [HeatStatus.armed, .running], [true, false])
    func anArmedOrRunningHeatComesBackStagedWithItsPendingResultKept(
        status: HeatStatus, withPending: Bool
    ) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            if withPending { try h.seedPending(heat, standardTimes) }
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            #expect(engine.snapshot.schedule.heats.map(\.status) == [.staged])
            let stored = try store.heatRecord(id: Int64(heat.id))
            #expect(stored?.status == .staged)
            #expect(try store.loadRunRecords().count == (withPending ? 4 : 0))
            #expect(try store.loadRunRecords().allSatisfy { $0.acceptedAt == nil })
        }
    }

    @Test(arguments: [HeatStatus.armed, .running], [true, false])
    func reopeningReportsWhichHeatWasRestagedAndWhetherItKeptTimes(
        status: HeatStatus, withPending: Bool
    ) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            if withPending { try h.seedPending(heat, standardTimes) }
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            #expect(
                engine.interruptedHeatRecovery
                    == InterruptedHeatRecovery(heatID: Int64(heat.id), hadPendingResult: withPending))
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .done, .voided])
    func anOrdinaryReopenReportsNoRecovery(status: HeatStatus) async throws {
        try await withEngine { h in
            try h.raceHeat(status)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            #expect(engine.interruptedHeatRecovery == nil)
        }
    }

    @Test func acknowledgingTheRecoveryClearsIt() async throws {
        try await withEngine { h in
            try h.raceHeat(.armed)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            engine.acknowledgeInterruptedHeatRecovery()
            #expect(engine.interruptedHeatRecovery == nil)
        }
    }

    @Test func theRestoreIsOneAuditedCommandAndANormalReopenWritesNothing() async throws {
        try await withEngine { h in
            try h.raceHeat(.armed, sequence: 1)
            let (_, store) = try reopen(h)
            let rows = try store.database.read {
                try AuditEntryRecord.filter(Column("command") == "restore-interrupted-heat").fetchAll($0)
            }
            #expect(rows.map(\.new) == ["staged"] && rows.map(\.old) == ["armed"])
            let count = try store.database.read { try AuditEntryRecord.fetchCount($0) }
            try store.close()
            let again = try EventStore.open(at: store.folder)
            defer { try? again.close() }
            _ = try RaceEngine(store: again)
            #expect(try again.database.read { try AuditEntryRecord.fetchCount($0) } == count)
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .done, .voided])
    func otherHeatsAreLeftAsTheyWere(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            #expect(engine.snapshot.schedule.heats.map(\.status) == [status])
            #expect(try store.heatRecord(id: Int64(heat.id))?.status == status)
        }
    }

    @Test func aRecoveredHeatAcceptsItsSavedResultFromStaged() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.seedPending(heat, standardTimes)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            try engine.acceptPending(heat: heat.id)
            #expect(try store.heatRecord(id: Int64(heat.id))?.status == .done)
        }
    }

    @Test func aRecoveredHeatCanDiscardItsSavedResultAndBeStagedAgain() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, standardTimes)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            try engine.discardPending(heat: heat.id)
            #expect(try store.loadRunRecords().isEmpty)
            #expect(try store.heatRecord(id: Int64(heat.id))?.status == .staged)
        }
    }

    @Test func aRecoveredHeatIsReplacedByStagingTheNextOne() async throws {
        try await withEngine { h in
            let running = try h.raceHeat(.running, sequence: 1)
            let next = try h.raceHeat(sequence: 2)
            let (engine, store) = try reopen(h)
            defer { try? store.close() }
            try await engine.stageHeat(next.id)
            #expect(try store.heatRecord(id: Int64(next.id))?.status == .staged)
            #expect(try store.heatRecord(id: Int64(running.id))?.status == .queued)
        }
    }
}

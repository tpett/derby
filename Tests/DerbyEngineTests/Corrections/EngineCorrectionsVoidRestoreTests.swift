import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsVoidRestore")
struct EngineCorrectionsVoidRestoreTests {
    @Test func voidingADoneHeatKeepsItsRunsButStopsThemCounting() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let runs = try h.runs(heat)
            try h.engine.voidHeat(heat.id)
            #expect(try h.status(heat) == .voided)
            #expect(try h.runs(heat) == runs)
            #expect(try h.countingRuns().isEmpty)
        }
    }

    @Test func voidingAQueuedHeatWorksLikeSkipping() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.queued)
            try h.engine.voidHeat(heat.id)
            #expect(try h.status(heat) == .voided)
        }
    }

    @Test func theVoidIsAuditedWithItsOldAndNewStatus() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let start = try h.auditRows().count
            try h.engine.voidHeat(heat.id)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(rows.map(\.command) == ["void-heat"])
            #expect(rows.map(\.field) == ["status"])
            #expect(rows.map(\.old) == ["done"])
            #expect(rows.map(\.new) == ["voided"])
        }
    }

    @Test func restoringAHeatWithAcceptedRunsReturnsItToDone() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            try h.engine.voidHeat(heat.id)
            try h.engine.restoreHeat(heat.id)
            #expect(try h.status(heat) == .done)
            #expect(try h.countingRuns().count == 4)
        }
    }

    @Test func restoringAHeatWithoutAcceptedRunsReturnsItToQueued() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.queued)
            try h.engine.voidHeat(heat.id)
            try h.engine.restoreHeat(heat.id)
            #expect(try h.status(heat) == .queued)
        }
    }

    @Test func restoringASkippedHeatReturnsItToQueued() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.queued)
            try h.engine.skipHeat(heat.id)
            try h.engine.restoreHeat(heat.id)
            #expect(try h.status(heat) == .queued)
        }
    }

    @Test func restoreIsAllowedWhileAnotherHeatIsInPlay() async throws {
        try await withEngine { h in
            let done = try h.seedHeat()
            try h.engine.voidHeat(done.id)
            let live = try h.raceHeat(.running, sequence: 2)
            try h.engine.restoreHeat(done.id)
            #expect(try h.status(done) == .done)
            #expect(try h.status(live) == .running)
        }
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .voided])
    func onlyQueuedOrDoneHeatsCanBeVoided(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.voidHeat(heat.id)
            }
            #expect(try h.status(heat) == status)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .armed, .running, .done])
    func onlyAVoidedHeatCanBeRestored(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.restoreHeat(heat.id)
            }
            #expect(try h.status(heat) == status)
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(42)) { try h.engine.voidHeat(42) }
            #expect(throws: EngineError.heatNotFound(42)) { try h.engine.restoreHeat(42) }
        }
    }

    @Test func voidingAReplacementBringsBackTheEarlierRun() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(acceptedAt: 10)
            let replacement = try h.seedHeat(
                sequence: 2, cars: first.entries, kind: .oneOff,
                results: [1: .finished(2_000_000)], acceptedAt: 20)
            let key = CountingKey(entry: EntryID(first.entries[1]!), stage: .main, lane: 1)
            #expect(try h.countingRuns()[key]?.heatID == replacement.id)
            try h.engine.voidHeat(replacement.id)
            #expect(try h.countingRuns()[key]?.heatID == first.id)
        }
    }

    @Test func restoringTheOriginalLeavesALaterReplacementCounting() async throws {
        try await withEngine { h in
            let first = try h.seedHeat(acceptedAt: 10)
            let replacement = try h.seedHeat(
                sequence: 2, cars: first.entries, kind: .oneOff, acceptedAt: 20)
            try h.engine.voidHeat(first.id)
            try h.engine.restoreHeat(first.id)
            let key = CountingKey(entry: EntryID(first.entries[1]!), stage: .main, lane: 1)
            #expect(try h.countingRuns()[key]?.heatID == replacement.id)
        }
    }
}

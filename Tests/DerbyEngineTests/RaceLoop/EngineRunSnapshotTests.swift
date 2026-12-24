import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRunSnapshot")
struct EngineRunSnapshotTests {
    @Test func aPendingResultIsPublishedWithoutAnAcceptedMark() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, [1: 3_100_000, 2: nil])
            try h.engine.reload()
            let runs = h.engine.snapshot.runs.filter { $0.heatID == heat.id }
            #expect(runs.map(\.lane) == [1, 2])
            #expect(runs.map(\.timeUs) == [3_100_000, nil])
            #expect(runs.map(\.isAccepted) == [false, false])
            #expect(runs.map(\.source) == [.timer, .timer])
            #expect(runs[0].entry == EntryID(heat.entries[1]!))
        }
    }

    @Test func acceptingMarksTheRunsAcceptedAndDiscardingRemovesThem() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            try h.engine.reload()
            try h.engine.discardPending(heat: heat.id)
            #expect(h.engine.snapshot.runs.isEmpty)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            let runs = h.engine.snapshot.runs
            #expect(runs.count == 4)
            #expect(runs.allSatisfy { $0.isAccepted && $0.source == .manual })
        }
    }

    @Test func aCorrectedTimeShowsInTheSnapshot() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            try h.engine.editRun(heat: heat.id, lane: 2, time: "4.5", outcome: .finished)
            #expect(h.engine.snapshot.runs.first { $0.lane == 2 }?.timeUs == 4_500_000)
        }
    }
}

import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsEditRuns")
struct EngineCorrectionsEditRunsTests {
    @Test func everyLaneIsEditedInOneAuditGroupAndOneReload() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(acceptedAt: 77)
            let before = try h.runs(heat)
            let start = try h.auditRows().count
            try h.engine.editRuns(
                heat: heat.id,
                edits: [
                    RunEdit(lane: 1, time: "2.9", outcome: .finished),
                    RunEdit(lane: 3, time: "", outcome: .dnf),
                ])
            let after = try h.runs(heat)
            #expect(after.map(\.id) == before.map(\.id))
            #expect(after.map(\.acceptedAt) == before.map(\.acceptedAt))
            #expect(after[0].timeUs == 2_900_000)
            #expect(after[2].outcome == .dnf)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["edit-runs"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(h.engine.snapshot.runs.first { $0.lane == 1 }?.timeUs == 2_900_000)
        }
    }

    @Test func aFailingLaterEditRollsBackTheEarlierOnes() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let runs = try h.runs(heat)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.invalidLaneResult(lane: 2, .invalidTime)) {
                try h.engine.editRuns(
                    heat: heat.id,
                    edits: [
                        RunEdit(lane: 1, time: "2.9", outcome: .finished),
                        RunEdit(lane: 2, time: "fast", outcome: .finished),
                    ])
            }
            #expect(try h.runs(heat) == runs)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aLaneWithNoRunRollsBackTheWholeSave() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            let runs = try h.runs(heat)
            #expect(throws: EngineError.runNotFound(heat: heat.id, lane: 3)) {
                try h.engine.editRuns(
                    heat: heat.id,
                    edits: [
                        RunEdit(lane: 1, time: "2.9", outcome: .finished),
                        RunEdit(lane: 3, time: "3", outcome: .finished),
                    ])
            }
            #expect(try h.runs(heat) == runs)
        }
    }

    @Test func theSameLaneTwiceIsRefusedBeforeAnythingIsWritten() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let runs = try h.runs(heat)
            #expect(throws: EngineError.invalidLaneResult(lane: 1, .duplicateLane)) {
                try h.engine.editRuns(
                    heat: heat.id,
                    edits: [
                        RunEdit(lane: 1, time: "2.9", outcome: .finished),
                        RunEdit(lane: 1, time: "2.8", outcome: .finished),
                    ])
            }
            #expect(try h.runs(heat) == runs)
        }
    }

    @Test func editsThatChangeNothingWriteNothing() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let audit = try h.auditRows().count
            try h.engine.editRuns(
                heat: heat.id, edits: [RunEdit(lane: 1, time: "3.1", outcome: .finished)])
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(999)) {
                try h.engine.editRuns(
                    heat: 999, edits: [RunEdit(lane: 1, time: "3", outcome: .finished)])
            }
        }
    }
}

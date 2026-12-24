import DerbyCore
import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopPending")
struct EngineRaceLoopPendingTests {
    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func discardingClearsThePendingResultAndLeavesTheStatus(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            try h.engine.discardPending(heat: heat.id)
            #expect(try h.runs(heat).isEmpty)
            #expect(try h.status(heat) == status)
            let rows = try h.auditRows(command: "discard-pending")
            #expect(rows.map(\.entity) == ["run", "run", "run", "run"])
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func theAuditRowsKeepWhatWasDiscarded() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1, 2])
            try h.seedPending(heat, [1: 3_100_000, 2: nil])
            try h.engine.discardPending(heat: heat.id)
            let reasons = try h.auditRows(command: "discard-pending").compactMap(\.reason)
            #expect(reasons.count == 2)
            #expect(reasons[0].contains("lane 1") && reasons[0].contains("3100000"))
            #expect(reasons[1].contains("lane 2") && !reasons[1].contains("3100000"))
        }
    }

    @Test func discardingKeepsAcceptedRunsOfTheHeat() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.addRun(entryID: heat.entries[1]!, heat: Int64(heat.id), attempt: 1, accepted: true)
            try h.seedPending(heat, [2: 3_200_000])
            try h.engine.discardPending(heat: heat.id)
            #expect(try h.runs(heat).map(\.lane) == [1])
        }
    }

    @Test func discardingWithNothingPendingIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            let before = try h.auditRows().count
            #expect(throws: EngineError.heatRefused(.noPendingResult)) {
                try h.engine.discardPending(heat: heat.id)
            }
            #expect(try h.auditRows().count == before)
        }
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func discardingOnAHeatNotInPlayIsRefusedAndKeepsTheRuns(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.discardPending(heat: heat.id)
            }
            #expect(try h.runs(heat).count == 4)
        }
    }

    @Test func aHeatCanBeRearmedAndHoldAFreshResultAfterTheOldOneIsDiscarded() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            try rig.h.seedPending(heat, standardTimes)
            try rig.engine.discardPending(heat: heat.id)
            try await rig.engine.arm(heat: heat.id)
            await rig.emitAndWait(.result(laneResults([1: 2_900_000, 2: 3_000_000, 3: 3_100_000, 4: 3_200_000])))
            #expect(try rig.h.runs(heat).map(\.timeUs) == [2_900_000, 3_000_000, 3_100_000, 3_200_000])
        }
    }
}

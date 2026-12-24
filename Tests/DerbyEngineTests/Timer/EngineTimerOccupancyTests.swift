import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerOccupancy")
struct EngineTimerOccupancyTests {
    @Test(arguments: [false, true])
    func armingSkipsTheLaneOfAWithdrawnOrRemovedCar(removed: Bool) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try rig.h.retire(seeded.entries[3]!, removed: removed)
            await rig.adapter.clearCalls()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(await rig.adapter.calls == [.reset, .arm([1, 2, 4])])
        }
    }

    @Test(arguments: [false, true])
    func aTimeInTheLaneOfAWithdrawnOrRemovedCarIsAnEmptyLaneWarning(removed: Bool) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            try rig.h.retire(seeded.entries[3]!, removed: removed)
            rig.engine.handleTimerEvent(
                .result(laneResults([1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.lane) == [1, 2, 4])
            #expect(rig.warnings == [.timeInEmptyLane(lane: 3, timeUs: 3_300_000)])
        }
    }

    @Test(arguments: [false, true])
    func theHeatLaneRowIsKeptSoAReinstatedCarReturns(removed: Bool) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            try rig.h.retire(seeded.entries[3]!, removed: removed)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000])))
            let lanes = try rig.h.rowCount("heat_lane")
            #expect(lanes == 4)
        }
    }
}

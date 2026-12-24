import DerbyCore
import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerNoResultReset")
struct EngineTimerNoResultResetTests {
    @Test func abortingTheHeatWithTheOfferWithdrawsIt() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
            try rig.engine.abort(heat: Int(seeded.heat))
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func abortingAnotherHeatLeavesTheOfferAlone() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            let other = try rig.h.addHeat(status: .queued, lanes: [5])
            #expect(throws: EngineError.self) { try rig.engine.abort(heat: Int(other.heat)) }
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
        }
    }

    @Test func rerunningTheHeatWithTheOfferWithdrawsIt() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            try rig.engine.rerunHeat(Int(seeded.heat))
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func acceptingTheHeatWithTheOfferWithdrawsIt() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            try rig.engine.accept(
                heat: Int(seeded.heat),
                typed: [1, 2, 3, 4].map { TypedLaneResult(lane: $0, time: "3.\($0)") })
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }
}

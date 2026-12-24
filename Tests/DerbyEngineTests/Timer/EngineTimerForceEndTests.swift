import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerForceEnd")
struct EngineTimerForceEndTests {
    @Test func aRunningHeatCanBeForceEnded() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.openGate()
            await rig.settle()
            #expect(rig.engine.timerState.supportsForceEnd)
            try await rig.engine.forceEndTimer()
            #expect(await rig.adapter.calls.last == .forceEnd)
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { $0 != .running })
    func aHeatThatIsNotRunningCannotBeForceEnded(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: status)
            await #expect(throws: EngineError.noRunningHeat) {
                try await rig.engine.forceEndTimer()
            }
            #expect(!(await rig.adapter.calls.contains(.forceEnd)))
        }
    }

    @Test func aDriverWithoutForceEndDisablesIt() async throws {
        try await withTimerRig(supportsForceEnd: false) { rig in
            try rig.h.addHeat(status: .running)
            #expect(!rig.engine.timerState.supportsForceEnd)
            await #expect(throws: EngineError.forceEndUnavailable) {
                try await rig.engine.forceEndTimer()
            }
            #expect(!(await rig.adapter.calls.contains(.forceEnd)))
        }
    }

    @Test func noTimerMeansNoForceEnd() async throws {
        try await withTimerRig(attach: false) { rig in
            try rig.h.addHeat(status: .running)
            #expect(!rig.engine.timerState.supportsForceEnd)
        }
    }
}

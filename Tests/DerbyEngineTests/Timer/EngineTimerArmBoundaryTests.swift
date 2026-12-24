import DerbyTimer
import Testing

@testable import DerbyEngine

private let staleResult = laneResults([1: 3_000_000, 2: 3_100_000, 3: 3_200_000, 4: 3_300_000])

@MainActor
@Suite("EngineTimerArmBoundary")
struct EngineTimerArmBoundaryTests {
    @Test func aResultBufferedDuringResetIsNotAppliedWhenTheHeatIsArmedRightAway() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            rig.timer.resetHook = { [timer = rig.timer] in timer.emit(.result(staleResult)) }
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            await flush()
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.isEmpty)
            #expect(rig.warnings == [.heat(.resultDiscardedBeforeArmed)])
        }
    }

    @Test func aResultAfterTheBoundaryIsAppliedToTheArmedHeat() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            rig.timer.resetHook = { [timer = rig.timer] in timer.emit(.result(staleResult)) }
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            rig.timer.emit(.result(staleResult))
            await flush()
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.count == 4)
            #expect(rig.warnings == [.heat(.resultDiscardedBeforeArmed)])
        }
    }
}

@MainActor
@Suite("EngineTimerArmBoundaryLimit")
struct EngineTimerArmBoundaryLimitTests {
    @Test func aResendThatReachesTheEngineAfterArmingBecomesAPendingResult() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            rig.timer.emit(.result(staleResult))
            #expect(await until { (try? rig.h.runs(heat: seeded.heat).count) == 4 })
            #expect(rig.warnings.isEmpty)
        }
    }
}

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
            await rig.engine.waitForTimerEvents(handled: 1)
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
            await rig.emitAndWait(.result(staleResult))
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
            await rig.emitAndWait(.result(staleResult))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.count == 4)
            #expect(rig.warnings.isEmpty)
        }
    }
}

@MainActor
@Suite("EngineTimerArmingInFlight")
struct EngineTimerArmingInFlightTests {
    @Test func theEngineReportsTheHeatItIsArmingOnlyWhileArmingRuns() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            #expect(rig.engine.armingHeat == nil)
            var during: Int64?
            try await rig.engine.armTimer(
                heat: seeded.heat, beforeArming: { during = rig.engine.armingHeat }, afterArmed: {})
            #expect(during == seeded.heat)
            #expect(rig.engine.armingHeat == nil)
        }
    }
}

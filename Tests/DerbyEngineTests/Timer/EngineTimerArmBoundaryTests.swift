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

private struct ArmFailure: Error {}

@MainActor
@Suite("EngineTimerArmingInFlight")
struct EngineTimerArmingInFlightTests {
    @Test func theFlagStaysSetWhileArmingIsSuspendedAndClearsAfter() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            #expect(rig.engine.armingHeat == nil)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let arming = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await rig.timer.waitForCall(.reset)
            #expect(rig.engine.armingHeat == seeded.heat)
            latch.open()
            try await arming.value
            #expect(rig.engine.armingHeat == nil)
        }
    }

    @Test func theFlagClearsWhenTheAfterArmedCallbackFails() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            await #expect(throws: ArmFailure.self) {
                try await rig.engine.armTimer(
                    heat: seeded.heat, beforeArming: {}, afterArmed: { throw ArmFailure() })
            }
            #expect(rig.engine.armingHeat == nil)
        }
    }

    @Test func theFlagClearsWhenTheAdapterFails() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            rig.timer.armError = ArmFailure()
            await #expect(throws: EngineError.self) { try await rig.engine.armTimer(heat: seeded.heat) }
            #expect(rig.engine.armingHeat == nil)
        }
    }

    @Test func theFlagClearsWhenArmingIsCancelledWhileSuspended() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let arming = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await rig.timer.waitForCall(.reset)
            arming.cancel()
            latch.open()
            _ = await arming.result
            #expect(rig.engine.armingHeat == nil)
        }
    }

    @Test func theFlagClearsWhenTheTimerSessionEndsWhileSuspended() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let arming = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await rig.timer.waitForCall(.reset)
            await rig.engine.detachTimer()
            latch.open()
            let outcome = await arming.result
            #expect(throws: EngineError.timerSessionEnded) { try outcome.get() }
            #expect(rig.engine.armingHeat == nil)
        }
    }
}

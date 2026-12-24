import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerCommandGate")
struct EngineTimerCommandGateTests {
    @Test func aTestRunIsRefusedWhenAHeatBecomesArmedWhileItsResetIsInFlight() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let starting = Task { try await rig.engine.startTestRun() }
            await rig.timer.waitForCall(.reset)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            latch.open()
            let outcome = await starting.result
            #expect(throws: EngineError.testRunBlocked(heat: seeded.heat)) { try outcome.get() }
            #expect(!rig.engine.timerState.testRunActive)
        }
    }

    @Test func timerCommandsRunOneAtATime() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged, lanes: [1, 2])
            let latch = Latch()
            rig.timer.resetLatch = latch
            let starting = Task { try await rig.engine.startTestRun() }
            await rig.timer.waitForCall(.reset)
            let arming = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await rig.engine.waitForTimerCommandWaiters(1)
            #expect(rig.timer.calls == [.connect, .reset])
            latch.open()
            try await starting.value
            try await arming.value
            #expect(
                rig.timer.calls == [
                    .connect, .reset, .arm([1, 2, 3, 4]), .reset, .arm([1, 2]),
                ])
            #expect(!rig.engine.timerState.testRunActive)
        }
    }

    @Test func aHeatThatArmedDuringAQueuedCommandIsNotReArmed() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let starting = Task { try await rig.engine.startTestRun() }
            await rig.timer.waitForCall(.reset)
            let arming = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await rig.engine.waitForTimerCommandWaiters(1)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            latch.open()
            _ = await starting.result
            let outcome = await arming.result
            #expect(throws: EngineError.heatNotArmable(.armed)) { try outcome.get() }
        }
    }

    @Test func aCommandInFlightIsReportedUntilItFinishes() async throws {
        try await withControlledRig { rig in
            #expect(!rig.engine.timerCommandInFlight)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let starting = Task { try await rig.engine.startTestRun() }
            await rig.timer.waitForCall(.reset)
            #expect(rig.engine.timerCommandInFlight)
            latch.open()
            try await starting.value
            #expect(!rig.engine.timerCommandInFlight)
        }
    }

    @Test func aFailedCommandStopsBeingInFlight() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .done)
            await #expect(throws: EngineError.self) { try await rig.engine.armTimer(heat: seeded.heat) }
            #expect(!rig.engine.timerCommandInFlight)
        }
    }

    @Test func withNoTimerAttachedNothingIsInFlight() async throws {
        try await withControlledRig(attach: false) { rig in
            #expect(!rig.engine.timerCommandInFlight)
        }
    }
}

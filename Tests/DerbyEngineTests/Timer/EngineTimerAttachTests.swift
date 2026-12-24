import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerAttach")
struct EngineTimerAttachTests {
    @Test func anAttachFinishingAfterDetachDoesNotMarkTheEngineConnected() async throws {
        try await withControlledRig(attach: false) { rig in
            let latch = Latch()
            rig.timer.connectLatch = latch
            let attaching = Task { try await rig.engine.attachTimer(rig.timer, scheduler: rig.scheduler) }
            #expect(await until { rig.timer.calls.contains(.connect) })
            await rig.engine.detachTimer()
            latch.open()
            let outcome = await attaching.result
            #expect(throws: (any Error).self) { try outcome.get() }
            #expect(rig.engine.timerState.connection == .detached)
        }
    }

    @Test func aStaleAttachThatSucceedsLeavesTheNewerOneInPlace() async throws {
        try await withControlledRig(attach: false) { rig in
            let latch = Latch()
            let stale = ControlledTimer()
            stale.connectLatch = latch
            let attaching = Task { try await rig.engine.attachTimer(stale, scheduler: rig.scheduler) }
            #expect(await until { stale.calls.contains(.connect) })
            try await rig.engine.attachTimer(rig.timer, scheduler: rig.scheduler)
            latch.open()
            let outcome = await attaching.result
            #expect(throws: (any Error).self) { try outcome.get() }
            #expect(rig.engine.timerState.connection == .connected(model: nil))
        }
    }

    @Test func aStaleAttachThatFailsDoesNotTearDownTheNewerOne() async throws {
        try await withControlledRig(attach: false) { rig in
            let latch = Latch()
            let stale = ControlledTimer()
            stale.connectLatch = latch
            stale.connectError = TimerRefused()
            let attaching = Task { try await rig.engine.attachTimer(stale, scheduler: rig.scheduler) }
            #expect(await until { stale.calls.contains(.connect) })
            try await rig.engine.attachTimer(rig.timer, scheduler: rig.scheduler)
            latch.open()
            _ = await attaching.result
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(rig.timer.calls.contains(.reset))
            #expect(rig.engine.timerState.connection == .connected(model: nil))
        }
    }
}

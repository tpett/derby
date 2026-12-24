import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerGateCancellation")
struct EngineTimerGateCancellationTests {
    @Test func aCommandCancelledWhileWaitingForTheGateNeverTouchesTheTimer() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let holder = Task { try await rig.engine.startTestRun() }
            #expect(await until { rig.timer.calls.contains(.reset) })
            let waiting = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await flush()
            waiting.cancel()
            latch.open()
            try await holder.value
            let outcome = await waiting.result
            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(rig.timer.calls == [.connect, .reset, .arm([1, 2, 3, 4])])
        }
    }

    @Test func aCommandCancelledBeforeItStartsNeverTouchesTheTimer() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let start = Latch()
            let task = Task {
                await start.wait()
                try await rig.engine.armTimer(heat: seeded.heat)
            }
            task.cancel()
            start.open()
            let outcome = await task.result
            #expect(throws: CancellationError.self) { try outcome.get() }
            #expect(rig.timer.calls == [.connect])
        }
    }

    @Test func theGateStillWorksAfterACancelledWaiter() async throws {
        try await withControlledRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let holder = Task { try await rig.engine.startTestRun() }
            #expect(await until { rig.timer.calls.contains(.reset) })
            let waiting = Task { try await rig.engine.armTimer(heat: seeded.heat) }
            await flush()
            waiting.cancel()
            latch.open()
            try await holder.value
            _ = await waiting.result
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(rig.timer.calls.suffix(2) == [.reset, .arm([1, 2, 3, 4])])
        }
    }
}

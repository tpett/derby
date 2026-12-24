import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerConnection")
struct EngineTimerConnectionTests {
    @Test func attachingConnectsAndReportsTheModel() async throws {
        try await withTimerRig { rig in
            await rig.settle()
            #expect(await rig.adapter.calls == [.connect])
            #expect(rig.engine.timerState.connection == .connected(model: "Simulator"))
        }
    }

    @Test func detachedUntilATimerIsAttached() async throws {
        try await withTimerRig(attach: false) { rig in
            #expect(rig.engine.timerState.connection == .detached)
        }
    }

    @Test func aDisconnectIsShownAndRetriedEveryTwoSeconds() async throws {
        try await withTimerRig(connectFailures: 0) { rig in
            await rig.settle()
            rig.engine.handleTimerEvent(.disconnected(reason: "cable pulled"))
            #expect(rig.engine.timerState.connection == .disconnected(reason: "cable pulled"))
            #expect(rig.scheduler.pendingDelays == [2])
        }
    }

    @Test func eachFailedRetryIsFollowedByAnotherTwoSecondsLaterUntilItConnects() async throws {
        try await withTimerRig { rig in
            await rig.settle()
            await rig.adapter.failNextConnects(2)
            rig.engine.handleTimerEvent(.disconnected(reason: nil))
            await rig.scheduler.advance(seconds: 1)
            #expect(await rig.adapter.calls == [.connect])
            await rig.scheduler.advance(seconds: 1)
            #expect(await rig.adapter.calls == [.connect, .connect])
            #expect(rig.scheduler.pendingDelays == [2])
            await rig.scheduler.advance(seconds: 2)
            #expect(await rig.adapter.calls == [.connect, .connect, .connect])
            #expect(rig.scheduler.pendingDelays == [2])
            await rig.scheduler.advance(seconds: 2)
            #expect(await rig.adapter.calls == [.connect, .connect, .connect, .connect])
            #expect(rig.scheduler.pendingDelays.isEmpty)
            await rig.settle()
            #expect(rig.engine.timerState.connection == .connected(model: "Simulator"))
        }
    }

    @Test func aFailedFirstConnectIsReportedAndLeavesNothingAttached() async throws {
        try await withTimerRig(connectFailures: 1, attach: false) { rig in
            await #expect(throws: EngineError.self) {
                try await rig.engine.attachTimer(rig.adapter, scheduler: rig.scheduler)
            }
            #expect(rig.engine.timerState.connection == .detached)
            #expect(rig.scheduler.pendingDelays.isEmpty)
        }
    }

    @Test func theHeatIsUntouchedWhileTheTimerIsGone() async throws {
        try await withTimerRig { rig in
            await rig.settle()
            let seeded = try rig.h.addHeat(status: .running)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])))
            let before = try rig.h.auditRows().count
            rig.engine.handleTimerEvent(.disconnected(reason: nil))
            await rig.scheduler.advance(seconds: 10)
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
            #expect(try rig.h.auditRows().count == before)
        }
    }

    @Test func detachingStopsTheRetries() async throws {
        try await withTimerRig { rig in
            await rig.settle()
            rig.engine.handleTimerEvent(.disconnected(reason: nil))
            await rig.engine.detachTimer()
            #expect(rig.scheduler.pendingDelays.isEmpty)
            #expect(rig.engine.timerState.connection == .detached)
        }
    }

    @Test func aDisconnectEventAfterDetachingIsIgnored() async throws {
        try await withTimerRig { rig in
            await rig.engine.detachTimer()
            rig.engine.handleTimerEvent(.disconnected(reason: "late"))
            #expect(rig.scheduler.pendingDelays.isEmpty)
            #expect(rig.engine.timerState.connection == .detached)
        }
    }

    @Test func aSimulatedDropMidRaceIsRetriedAndTheHeatIsUnchanged() async throws {
        try await withTimerRig(faults: [.disconnect]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            #expect(rig.engine.timerState.connection == .disconnected(reason: "Simulated disconnect"))
            #expect(rig.scheduler.pendingDelays == [2, 30])
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
        }
    }
}

import DerbyStore
import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

private struct WeakEngine {
    weak var engine: RaceEngine?
}

@MainActor
private func standaloneEngine(in root: URL) throws -> RaceEngine {
    let store = try EventStore.create(at: root.appendingPathComponent("Spring.derby"))
    return try RaceEngine(store: store, clock: { at(5_000) })
}

private func temporaryRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("derby-engine-lifecycle-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

@MainActor
@Suite("EngineTimerLifecycle")
struct EngineTimerLifecycleTests {
    @Test func releasingTheEngineStopsTheEventsAndScheduledWork() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let timer = ControlledTimer()
        let scheduler = ManualScheduler()
        var weakEngine = WeakEngine()
        do {
            let engine = try standaloneEngine(in: root)
            weakEngine.engine = engine
            try await engine.attachTimer(timer, scheduler: scheduler)
            timer.emit(.disconnected(reason: nil))
            await engine.waitForTimerEvents(handled: 1)
            #expect(scheduler.pendingDelays == [2])
        }
        await timer.waitForTermination()
        #expect(weakEngine.engine == nil)
        #expect(scheduler.pendingDelays.isEmpty)
        #expect(timer.eventsTerminated)
    }

    @Test func aReconnectInFlightDoesNotKeepTheEngineAlive() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let timer = ControlledTimer()
        let scheduler = ManualScheduler()
        let latch = Latch()
        var weakEngine = WeakEngine()
        var advancing: Task<Void, Never>?
        do {
            let engine = try standaloneEngine(in: root)
            weakEngine.engine = engine
            try await engine.attachTimer(timer, scheduler: scheduler)
            timer.emit(.disconnected(reason: nil))
            await engine.waitForTimerEvents(handled: 1)
            timer.connectLatch = latch
            advancing = Task { await scheduler.advance(seconds: 2) }
            await timer.waitForCall(.connect, count: 2)
        }
        await timer.waitForTermination()
        #expect(weakEngine.engine == nil)
        #expect(scheduler.cancelCount > 0)
        latch.open()
        await advancing?.value
    }

    @Test func aClosedEventStreamEndsTheSession() async throws {
        try await withControlledRig { rig in
            try rig.h.addHeat(status: .armed)
            await rig.emitAndWait(.gateOpened)
            await rig.emitAndWait(.disconnected(reason: nil))
            #expect(rig.scheduler.pendingDelays == [2, 30])
            let pump = try #require(rig.engine.timerSession?.pump)
            rig.timer.finish()
            await pump.value
            #expect(rig.scheduler.pendingDelays.isEmpty)
            #expect(rig.engine.timerState.connection == .detached)
        }
    }

    @Test func detachingDuringASuspendedReconnectCancelsItAndStaysDetached() async throws {
        try await withControlledRig { rig in
            let latch = Latch()
            await rig.emitAndWait(.disconnected(reason: nil))
            rig.timer.connectLatch = latch
            let advancing = Task { await rig.scheduler.advance(seconds: 2) }
            await rig.timer.waitForCall(.connect, count: 2)
            await rig.engine.detachTimer()
            #expect(rig.scheduler.cancelCount > 0)
            latch.open()
            await advancing.value
            #expect(rig.engine.timerState.connection == .detached)
            #expect(rig.scheduler.pendingDelays.isEmpty)
            #expect(rig.timer.calls.filter { $0 == .connect }.count == 2)
        }
    }
}

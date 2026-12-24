import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

/// Holds back every event the wrapped timer emits until `release()`. That is the interleaving a
/// loaded machine produces on its own: the adapter has yielded, the engine's pump has not yet been
/// scheduled to take the event.
final class GatedTimer: TimerAdapter {
    let events: AsyncStream<TimerEvent>
    let supportsForceEnd: Bool
    private let inner: SimulatorTimer
    private let gate = Latch()
    private let forwarder: Task<Void, Never>

    @MainActor
    init(_ inner: SimulatorTimer) {
        self.inner = inner
        supportsForceEnd = inner.supportsForceEnd
        let (stream, continuation) = AsyncStream<TimerEvent>.makeStream()
        events = stream
        let gate = gate
        forwarder = Task { @MainActor in
            for await event in inner.events {
                await gate.wait()
                continuation.yield(event)
            }
            continuation.finish()
        }
    }

    deinit { forwarder.cancel() }

    @MainActor func release() { gate.open() }

    func connect() async throws { try await inner.connect() }
    func disconnect() async { await inner.disconnect() }
    func reset() async throws { try await inner.reset() }
    func arm(lanes: Set<Int>) async throws { try await inner.arm(lanes: lanes) }
    func forceEnd() async throws { try await inner.forceEnd() }
}

@MainActor
@Suite("EngineTimerSettle")
struct EngineTimerSettleTests {
    @Test func settlingWaitsForEventsTheSimulatorEmittedButThePumpHasNotReceived() async throws {
        try await withEngine { h in
            let sim = SimulatorTimer(configuration: .init(seed: 11))
            let gated = GatedTimer(sim)
            try await h.engine.attachTimer(gated, scheduler: ManualScheduler())
            let seeded = try h.addHeat(status: .staged)
            try await h.engine.arm(heat: Int(seeded.heat))
            try await sim.runHeat()
            let delivery = Thread { [gated] in
                Thread.sleep(forTimeInterval: 0.1)
                Task { @MainActor in gated.release() }
            }
            delivery.start()
            await h.engine.settleTimer(sim)
            try h.engine.acceptPending(heat: Int(seeded.heat))
            #expect(try h.heatStatus(seeded.heat) == .done)
            await sim.finishEvents()
        }
    }
}

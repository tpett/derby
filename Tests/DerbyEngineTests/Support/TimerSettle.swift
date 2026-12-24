import DerbyTimer

@testable import DerbyEngine

extension RaceEngine {
    /// Returns once the pump has handled every event `sim` has emitted to the attached session.
    /// Counting events, not main-queue turns, keeps this exact when the pump is slow to wake.
    /// Use it only when `sim` was the one adapter attached since the session began.
    func settleTimer(_ sim: SimulatorTimer) async {
        await waitForTimerEvents(handled: await sim.eventsEmitted)
    }
}

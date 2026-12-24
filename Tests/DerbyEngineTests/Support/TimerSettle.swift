import DerbyTimer

@testable import DerbyEngine

extension RaceEngine {
    func settleTimer(_ sim: SimulatorTimer) async {
        await drainTimerEvents()
    }
}

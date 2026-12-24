import DerbyCore
import DerbyEngine
import DerbyTimer
import Observation

@MainActor
@Observable
final class TimerHub {
    let engine: RaceEngine
    let scheduler: any TimerScheduler
    @ObservationIgnored private let makeAdapter: @MainActor (TimerChoice) -> (any TimerAdapter)?

    @ObservationIgnored private var activeAdapter: (any TimerAdapter)?

    private(set) var choice: TimerChoice = .manual
    private(set) var isSwitching = false

    init(
        engine: RaceEngine, scheduler: any TimerScheduler = LiveTimerScheduler(),
        makeAdapter: @escaping @MainActor (TimerChoice) -> (any TimerAdapter)? = TimerHub.defaultAdapter
    ) {
        self.engine = engine
        self.scheduler = scheduler
        self.makeAdapter = makeAdapter
    }

    static let commandInFlightReason = "The timer is busy arming. Wait for it to finish or stop the test run."

    static func defaultAdapter(_ choice: TimerChoice) -> (any TimerAdapter)? {
        choice == .simulator ? SimulatorTimer() : nil
    }

    var isSimulatorActive: Bool {
        choice == .simulator && engine.timerState.connection != .detached
    }

    var simulator: SimulatorTimer? {
        isSimulatorActive ? activeAdapter as? SimulatorTimer : nil
    }

    func simulateRun() async throws {
        guard let simulator else { throw TimerSwitchError.noSimulator }
        try await simulator.runHeat()
    }

    var switchBlockedReason: String? {
        guard
            let heat = engine.snapshot.schedule.heats.first(where: {
                $0.status == .armed || $0.status == .running
            })
        else { return engine.timerCommandInFlight ? Self.commandInFlightReason : nil }
        let state = heat.status == .armed ? "Armed" : "Running"
        return "Heat \(heat.sequence) is \(state). Finish or abort it before changing the timer."
    }

    func select(_ next: TimerChoice) async throws {
        try admit()
        if next == choice, next == .manual || engine.timerState.connection != .detached { return }
        try await replace(with: next)
    }

    func reattach() async throws {
        try admit()
        guard choice != .manual else { throw TimerSwitchError.noTimerChosen }
        try await replace(with: choice)
    }

    func detach() async {
        await engine.detachTimer()
        activeAdapter = nil
        choice = .manual
    }

    private func admit() throws {
        guard !isSwitching else { throw TimerSwitchError.busy }
        if let reason = switchBlockedReason { throw TimerSwitchError.blocked(reason) }
    }

    private func replace(with next: TimerChoice) async throws {
        isSwitching = true
        defer { isSwitching = false }
        if next == .manual {
            await engine.detachTimer()
            activeAdapter = nil
            choice = .manual
            return
        }
        guard let adapter = makeAdapter(next) else { throw TimerSwitchError.unavailable }
        do {
            try await engine.attachTimer(adapter, scheduler: scheduler)
            activeAdapter = adapter
            choice = next
        } catch let error as EngineError {
            if error != .timerSessionEnded {
                activeAdapter = nil
                choice = .manual
            }
            throw TimerSwitchError.engine(error)
        }
    }
}

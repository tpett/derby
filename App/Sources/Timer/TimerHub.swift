import DerbyCore
import DerbyEngine
import DerbyTimer
import Observation

@MainActor
@Observable
final class TimerHub {
    let engine: RaceEngine
    let scheduler: any TimerScheduler
    @ObservationIgnored private let makeAdapter: (@MainActor (TimerChoice) -> (any TimerAdapter)?)?
    @ObservationIgnored private let makeLink: @MainActor (String) -> any SerialLink

    @ObservationIgnored private var activeAdapter: (any TimerAdapter)?

    private(set) var choice: TimerChoice = .manual
    private(set) var isSwitching = false
    private(set) var serialPort: String?

    init(
        engine: RaceEngine, scheduler: any TimerScheduler = LiveTimerScheduler(),
        makeAdapter: (@MainActor (TimerChoice) -> (any TimerAdapter)?)? = nil,
        makeLink: @escaping @MainActor (String) -> any SerialLink = { PosixSerialLink(path: $0) }
    ) {
        self.engine = engine
        self.scheduler = scheduler
        self.makeAdapter = makeAdapter
        self.makeLink = makeLink
    }

    static let commandInFlightReason = "The timer is busy arming. Wait for it to finish or stop the test run."

    func selectSerialPort(_ path: String?) {
        serialPort = path
    }

    func makeCaptureLink() -> (any SerialLink)? {
        serialPort.map(makeLink)
    }

    var isUSBActive: Bool {
        choice == .usb && engine.timerState.connection != .detached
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
        let recorder = ConnectErrorRecorder()
        let adapter = try adapter(for: next, recorder: recorder)
        do {
            try await engine.attachTimer(adapter, scheduler: scheduler)
            activeAdapter = adapter
            choice = next
        } catch let error as EngineError {
            if error != .timerSessionEnded {
                activeAdapter = nil
                choice = .manual
            }
            if case .timerCommandFailed = error, let failure = recorder.failure {
                throw TimerSwitchError.serial(failure)
            }
            throw TimerSwitchError.engine(error)
        }
    }

    private func adapter(for choice: TimerChoice, recorder: ConnectErrorRecorder) throws -> any TimerAdapter {
        if let makeAdapter {
            guard let adapter = makeAdapter(choice) else { throw TimerSwitchError.unavailable }
            return adapter
        }
        switch choice {
        case .simulator: return SimulatorTimer()
        case .usb:
            guard let port = serialPort else { throw TimerSwitchError.noPort }
            guard let profile = (try? engine.timerSettings())?.profile else { throw TimerSwitchError.noProfile }
            guard let serial = try? SerialTimerAdapter(link: makeLink(port), profile: profile) else {
                throw TimerSwitchError.noProfile
            }
            return recorder.wrapping(serial)
        case .manual: throw TimerSwitchError.unavailable
        }
    }
}

/// The engine reduces a failed connect to text; this keeps the typed serial error for the operator message.
@MainActor
private final class ConnectErrorRecorder {
    private(set) var failure: SerialAdapterError?

    func wrapping(_ adapter: SerialTimerAdapter) -> any TimerAdapter {
        RecordingAdapter(inner: adapter) { [weak self] in self?.failure = $0 }
    }
}

private final class RecordingAdapter: TimerAdapter, @unchecked Sendable {
    let inner: SerialTimerAdapter
    let record: @MainActor (SerialAdapterError) -> Void

    init(inner: SerialTimerAdapter, record: @escaping @MainActor (SerialAdapterError) -> Void) {
        self.inner = inner
        self.record = record
    }

    var events: AsyncStream<TimerEvent> { inner.events }
    var supportsForceEnd: Bool { inner.supportsForceEnd }

    func connect() async throws {
        do { try await inner.connect() } catch let error as SerialAdapterError {
            await record(error)
            throw error
        }
    }

    func disconnect() async { await inner.disconnect() }
    func reset() async throws { try await inner.reset() }
    func arm(lanes: Set<Int>) async throws { try await inner.arm(lanes: lanes) }
    func forceEnd() async throws { try await inner.forceEnd() }
}

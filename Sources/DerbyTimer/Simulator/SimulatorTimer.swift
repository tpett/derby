public enum SimulatorError: Error, Equatable, Sendable {
    case notConnected
    case notArmed
}

/// Emits events synchronously on each call, so tests need no sleeps.
public actor SimulatorTimer: TimerAdapter {
    public nonisolated let events: AsyncStream<TimerEvent>
    public nonisolated let supportsForceEnd: Bool

    private let continuation: AsyncStream<TimerEvent>.Continuation
    private let configuration: SimulatorConfiguration
    private var generator: SeededGenerator
    private var connected = false
    private var armedLanes: Set<Int>?
    private var running = false
    private var lastResult: [LaneResult]?
    /// Every event yielded so far, including duplicates. A consumer that has handled this many
    /// events has seen everything the simulator has sent.
    public private(set) var eventsEmitted = 0

    public init(configuration: SimulatorConfiguration = .init()) {
        (events, continuation) = AsyncStream.makeStream()
        self.configuration = configuration
        supportsForceEnd = configuration.supportsForceEnd
        generator = SeededGenerator(seed: configuration.seed)
    }

    public func connect() async throws {
        connected = true
        emit(.connected(model: "Simulator"))
    }

    public func disconnect() async {
        guard connected else { return }
        drop(reason: nil)
    }

    public func reset() async throws {
        try requireConnected()
        armedLanes = nil
        running = false
        if configuration.faults.contains(.earlyResult) {
            emit(.result(lastResult ?? makeResult(lanes: [1, 2, 3, 4])))
        }
    }

    public func arm(lanes: Set<Int>) async throws {
        try requireConnected()
        armedLanes = lanes
    }

    public func forceEnd() async throws {
        guard supportsForceEnd, running else { return }
        finishRace()
    }

    public func openGate() throws {
        try requireConnected()
        guard armedLanes != nil else { throw SimulatorError.notArmed }
        running = true
        if !configuration.faults.contains(.noGateEvent) {
            emit(.gateOpened)
        }
    }

    public func finishRace() {
        guard running, let lanes = armedLanes else { return }
        running = false
        armedLanes = nil
        let faults = configuration.faults
        if faults.contains(.disconnect) {
            drop(reason: "Simulated disconnect")
            return
        }
        let result = makeResult(lanes: lanes)
        lastResult = result
        if faults.contains(.noResult) { return }
        emit(.result(result))
        if faults.contains(.duplicateResult) { emit(.result(result)) }
    }

    public func runHeat() throws {
        try openGate()
        finishRace()
    }

    public func finishEvents() {
        continuation.finish()
    }

    private func emit(_ event: TimerEvent) {
        eventsEmitted += 1
        continuation.yield(event)
    }

    private func requireConnected() throws {
        guard connected else { throw SimulatorError.notConnected }
    }

    private func drop(reason: String?) {
        connected = false
        armedLanes = nil
        running = false
        emit(.disconnected(reason: reason))
    }

    private func makeResult(lanes: Set<Int>) -> [LaneResult] {
        let sorted = lanes.sorted()
        var times: [(lane: Int, time: Int)] = []
        for lane in sorted {
            let offset = Int.random(
                in: -configuration.jitter...configuration.jitter, using: &generator)
            if !configuration.faults.contains(.missingLane(lane)) {
                times.append((lane, configuration.baseTime + offset))
            }
        }
        let ranked = times.enumerated().sorted {
            ($0.element.time, $0.element.lane) < ($1.element.time, $1.element.lane)
        }
        var place: [Int: Int] = [:]
        for (rank, entry) in ranked.enumerated() { place[entry.element.lane] = rank + 1 }
        return sorted.map { lane in
            if let t = times.first(where: { $0.lane == lane }) {
                LaneResult(lane: lane, time: t.time, place: place[lane])
            } else {
                LaneResult(lane: lane, time: nil, place: nil)
            }
        }
    }
}

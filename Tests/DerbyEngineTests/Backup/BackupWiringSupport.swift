import DerbyCore
@testable import DerbyStore
import Foundation

@testable import DerbyEngine

@MainActor
final class FakeTicker: BackupTicker {
    private(set) var interval: Int64?
    private(set) var stops = 0
    private var tick: (@MainActor () -> Void)?

    func start(every microseconds: Int64, _ tick: @escaping @MainActor () -> Void) {
        interval = microseconds
        self.tick = tick
    }

    func stop() {
        stops += 1
        tick = nil
    }

    var isRunning: Bool { tick != nil }

    func fire() { tick?() }
}

struct DiskFull: Error {}

actor FakeCoordinator: BackupTriggering {
    struct Call: Equatable {
        var destination: BackupDestination
        var now: Timestamp
    }

    let destination: BackupDestination
    private(set) var calls: [Call] = []
    private(set) var finished = 0
    var failure: (any Error)?
    var gate: OpenGate?

    init(destination: BackupDestination, failure: (any Error)? = nil, gate: OpenGate? = nil) {
        self.destination = destination
        self.failure = failure
        self.gate = gate
    }

    func fail(with error: (any Error)?) { failure = error }

    func trigger(_ trigger: BackupTrigger, now: Timestamp) async throws -> BackupReport? {
        calls.append(Call(destination: destination, now: now))
        if let gate { await gate.wait() }
        finished += 1
        if let failure { throw failure }
        return BackupReport(
            snapshot: BackupSnapshot(
                timestamp: now, folder: destination.folder, destination: destination),
            pruned: [])
    }
}

actor OpenGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        opened = true
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume() }
    }
}

@MainActor
final class FakeCoordinators {
    private(set) var made: [FakeCoordinator] = []
    var failure: (any Error)?
    var gate: OpenGate?

    func make(_ store: EventStore, _ destination: BackupDestination, _ schedule: BackupSchedule)
        -> any BackupTriggering
    {
        let coordinator = FakeCoordinator(destination: destination, failure: failure, gate: gate)
        made.append(coordinator)
        return coordinator
    }

    func calls() async -> [FakeCoordinator.Call] {
        var all: [FakeCoordinator.Call] = []
        for coordinator in made { all += await coordinator.calls }
        return all.sorted { $0.now < $1.now }
    }
}

final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var micros: Int64

    init(_ micros: Int64) { self.micros = micros }

    func advance(by delta: Int64) {
        lock.lock()
        micros += delta
        lock.unlock()
    }

    var now: Timestamp {
        lock.lock()
        defer { lock.unlock() }
        return Timestamp(microsecondsSinceEpoch: micros)
    }
}

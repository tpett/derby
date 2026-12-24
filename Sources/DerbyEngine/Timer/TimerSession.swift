import DerbyTimer

@MainActor
final class TimerSession {
    let adapter: any TimerAdapter
    let scheduler: any TimerScheduler
    let gate = TimerCommandGate()
    var pump: Task<Void, Never>?
    var retry: TimerScheduledTask?
    var retryGeneration = 0
    var timeout: TimerScheduledTask?
    var handledEvents = 0
    var pumpWaiting = false
    var pumpEnded = false

    init(adapter: any TimerAdapter, scheduler: any TimerScheduler) {
        self.adapter = adapter
        self.scheduler = scheduler
    }

    isolated deinit { end() }

    func end() {
        pump?.cancel()
        cancelScheduled()
    }

    func cancelScheduled() {
        retry?.cancel()
        retry = nil
        timeout?.cancel()
        timeout = nil
    }
}

/// Timer commands that suspend on the adapter run one at a time, in the order they were issued.
@MainActor
final class TimerCommandGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run<T>(_ body: () async throws -> T) async rethrows -> T {
        if busy {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            busy = true
        }
        defer {
            if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
        }
        return try await body()
    }
}

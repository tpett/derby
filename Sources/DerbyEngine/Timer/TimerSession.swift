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

@MainActor
final class TimerCommandGate {
    private var busy = false
    private var nextID = 0
    private var waiters: [(id: Int, continuation: CheckedContinuation<Void, any Error>)] = []

    func run<T>(_ body: () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        if busy {
            let id = nextID
            nextID += 1
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { waiters.append((id, $0)) }
            } onCancel: {
                Task { @MainActor in self.cancelWaiter(id) }
            }
        } else {
            busy = true
        }
        defer {
            if waiters.isEmpty { busy = false } else { waiters.removeFirst().continuation.resume() }
        }
        try Task.checkCancellation()
        return try await body()
    }

    private func cancelWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

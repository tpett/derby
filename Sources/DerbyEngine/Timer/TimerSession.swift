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
    private(set) var handledEvents = 0
    private(set) var isEnded = false
    private var handledWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    var pumpWaiting = false
    var pumpEnded = false

    init(adapter: any TimerAdapter, scheduler: any TimerScheduler) {
        self.adapter = adapter
        self.scheduler = scheduler
    }

    isolated deinit { end() }

    func end() {
        isEnded = true
        pump?.cancel()
        cancelScheduled()
        resumeHandledWaiters(upTo: Int.max)
    }

    func eventHandled() {
        handledEvents += 1
        resumeHandledWaiters(upTo: handledEvents)
    }

    func waitForHandled(_ count: Int) async {
        if handledEvents >= count || isEnded { return }
        await withCheckedContinuation { handledWaiters.append((count, $0)) }
    }

    private func resumeHandledWaiters(upTo handled: Int) {
        let ready = handledWaiters.filter { $0.count <= handled }
        handledWaiters.removeAll { $0.count <= handled }
        for waiter in ready { waiter.continuation.resume() }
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
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    var isBusy: Bool { busy }

    func waitForWaiters(_ count: Int) async {
        if waiters.count >= count { return }
        await withCheckedContinuation { watchers.append((count, $0)) }
    }

    func run<T>(_ body: () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        if busy {
            let id = nextID
            nextID += 1
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation {
                    waiters.append((id, $0))
                    resumeWatchers()
                }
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

    private func resumeWatchers() {
        let ready = watchers.filter { $0.count <= waiters.count }
        watchers.removeAll { $0.count <= waiters.count }
        for watcher in ready { watcher.continuation.resume() }
    }

    private func cancelWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

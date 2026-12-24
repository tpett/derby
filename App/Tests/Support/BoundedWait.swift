import Foundation
import Observation
import XCTest

struct WaitTimeout: Error, CustomStringConvertible {
    var what: String
    var timeout: Duration

    var description: String { "Timed out after \(timeout) waiting for \(what)" }
}

/// Waits that end at a deadline instead of hanging the test run when the awaited callback never comes.
@MainActor
enum BoundedWait {
    nonisolated static let defaultTimeout: Duration = .seconds(10)

    /// For state the condition reads through observation; wakes on each change and at the deadline.
    static func until(timeout: Duration = defaultTimeout, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            await Wake.untilChangeOrDeadline(deadline, observing: condition)
        }
        return true
    }

    /// For state nothing observes, such as a test double's counters.
    static func polling(timeout: Duration = defaultTimeout, _ condition: @MainActor () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while await !condition() {
            if ContinuousClock.now >= deadline { return false }
            await Task.yield()
        }
        return true
    }

    static func require(
        _ what: String, timeout: Duration = defaultTimeout, _ condition: @MainActor () -> Bool
    ) async throws {
        if await !until(timeout: timeout, condition) { throw WaitTimeout(what: what, timeout: timeout) }
    }

    static func requirePolling(
        _ what: String, timeout: Duration = defaultTimeout, _ condition: @MainActor () async -> Bool
    ) async throws {
        if await !polling(timeout: timeout, condition) { throw WaitTimeout(what: what, timeout: timeout) }
    }
}

private final class Wake: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var fired = false
    private var timer: Task<Void, Never>?

    @MainActor
    static func untilChangeOrDeadline(
        _ deadline: ContinuousClock.Instant, observing condition: @MainActor () -> Bool
    ) async {
        let wake = Wake()
        await withCheckedContinuation { continuation in
            wake.arm(continuation)
            withObservationTracking {
                _ = condition()
            } onChange: {
                wake.fire()
            }
            wake.start(
                Task {
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    wake.fire()
                })
        }
    }

    private func arm(_ next: CheckedContinuation<Void, Never>) {
        lock.withLock { continuation = next }
    }

    private func start(_ task: Task<Void, Never>) {
        let stale = lock.withLock {
            if fired { return true }
            timer = task
            return false
        }
        if stale { task.cancel() }
    }

    func fire() {
        let (waiting, pending) = lock.withLock {
            fired = true
            defer { continuation = nil }
            return (continuation, timer)
        }
        pending?.cancel()
        waiting?.resume()
    }
}

@MainActor
func waitUntil(
    _ what: String = "the expected state", timeout: Duration = BoundedWait.defaultTimeout,
    file: StaticString = #filePath, line: UInt = #line, _ condition: @MainActor () -> Bool
) async {
    if await !BoundedWait.until(timeout: timeout, condition) {
        XCTFail(WaitTimeout(what: what, timeout: timeout).description, file: file, line: line)
    }
}

@MainActor
func waitPolling(
    _ what: String, timeout: Duration = BoundedWait.defaultTimeout,
    file: StaticString = #filePath, line: UInt = #line, _ condition: @MainActor () async -> Bool
) async {
    if await !BoundedWait.polling(timeout: timeout, condition) {
        XCTFail(WaitTimeout(what: what, timeout: timeout).description, file: file, line: line)
    }
}

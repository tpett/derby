import Foundation

@testable import DerbyTimer

final class FakeSerialLink: SerialLink, @unchecked Sendable {
    let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let lock = NSLock()
    private var _opens: [SerialSettings] = []
    private var _closes = 0
    private var _sent: [Data] = []
    private var _openOutcome: SerialLinkEvent? = .opened
    private var _sendSucceeds = true
    private var _holdCloses = false
    private var _heldCloses = 0

    init() { (events, continuation) = AsyncStream.makeStream() }

    var opens: [SerialSettings] { lock.withLock { _opens } }
    var closes: Int { lock.withLock { _closes } }
    var sent: [Data] { lock.withLock { _sent } }

    func failOpen(code: Int32) { lock.withLock { _openOutcome = .error(code: code) } }
    func deferOpen() { lock.withLock { _openOutcome = nil } }
    func holdCloses() { lock.withLock { _holdCloses = true } }

    func completeCloses(failingWith code: Int32? = nil) {
        let held = lock.withLock {
            defer { _heldCloses = 0 }
            return _heldCloses
        }
        let event: SerialLinkEvent = code.map { .closeFailed(code: $0) } ?? .closed
        for _ in 0..<held { continuation.yield(event) }
    }

    func succeedOpen() { lock.withLock { _openOutcome = .opened } }
    func failSends() { lock.withLock { _sendSucceeds = false } }

    func inject(_ event: SerialLinkEvent) { continuation.yield(event) }
    func inject(_ text: String) { continuation.yield(.received(Data(text.utf8))) }

    func open(settings: SerialSettings) {
        let outcome = lock.withLock {
            _opens.append(settings)
            return _openOutcome
        }
        if let outcome { continuation.yield(outcome) }
    }

    func close() {
        let held = lock.withLock {
            _closes += 1
            if _holdCloses { _heldCloses += 1 }
            return _holdCloses
        }
        if !held { continuation.yield(.closed) }
    }

    func send(_ data: Data) -> Bool {
        lock.withLock {
            _sent.append(data)
            return _sendSucceeds
        }
    }
}

final class MemoryLog: TimerLogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var _lines: [String] = []
    var lines: [String] { lock.withLock { _lines } }
    func write(_ line: String) { lock.withLock { _lines.append(line) } }
}

final class EventReader: @unchecked Sendable {
    private let lock = NSLock()
    private var buffered: [TimerEvent] = []
    private var task: Task<Void, Never>?

    init(_ adapter: some TimerAdapter) {
        let stream = adapter.events
        task = Task { [self] in
            for await event in stream { lock.withLock { buffered.append(event) } }
        }
    }

    deinit { task?.cancel() }

    /// Returns fewer than `count` events if they do not arrive within five seconds.
    func next(_ count: Int) async -> [TimerEvent] {
        let deadline = Date().addingTimeInterval(5)
        while lock.withLock({ buffered.count }) < count, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return lock.withLock {
            let out = Array(buffered.prefix(count))
            buffered.removeFirst(out.count)
            return out
        }
    }
}

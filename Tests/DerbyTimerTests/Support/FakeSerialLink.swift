import Foundation

@testable import DerbyTimer

final class FakeSerialLink: SerialLink, @unchecked Sendable {
    let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let lock = NSLock()
    private var _opens: [Int] = []
    private var _closes = 0
    private var _sent: [Data] = []
    private var _openOutcome: SerialLinkEvent? = .opened
    private var _sendSucceeds = true

    init() { (events, continuation) = AsyncStream.makeStream() }

    var opens: [Int] { lock.withLock { _opens } }
    var closes: Int { lock.withLock { _closes } }
    var sent: [Data] { lock.withLock { _sent } }

    func failOpen(code: Int32) { lock.withLock { _openOutcome = .error(code: code) } }
    func succeedOpen() { lock.withLock { _openOutcome = .opened } }
    func failSends() { lock.withLock { _sendSucceeds = false } }

    func inject(_ event: SerialLinkEvent) { continuation.yield(event) }
    func inject(_ text: String) { continuation.yield(.received(Data(text.utf8))) }

    func open(baudRate: Int) {
        let outcome = lock.withLock {
            _opens.append(baudRate)
            return _openOutcome
        }
        if let outcome { continuation.yield(outcome) }
    }

    func close() {
        lock.withLock { _closes += 1 }
        continuation.yield(.closed)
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

struct EventReader {
    var iterator: AsyncStream<TimerEvent>.AsyncIterator

    init(_ adapter: some TimerAdapter) { iterator = adapter.events.makeAsyncIterator() }

    mutating func next(_ count: Int) async -> [TimerEvent] {
        var out: [TimerEvent] = []
        while out.count < count, let event = await iterator.next() { out.append(event) }
        return out
    }
}

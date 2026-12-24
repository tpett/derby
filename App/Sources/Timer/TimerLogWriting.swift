import Foundation

protocol TimerLogWriting: Sendable {
    func write(_ text: String, to url: URL) throws
}

struct AtomicTimerLogWriter: TimerLogWriting {
    func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}

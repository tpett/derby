import Foundation

/// The event contract: after `open`, exactly one of `.opened` (the port is configured and reading) or
/// `.error` (the open failed and the port is not held). After `.opened`, bytes arrive as `.received` and a
/// vanished device as `.removed` or an `.error` with a disconnect code. The caller always ends a session
/// with `close()`, whatever happened before it.
public enum SerialLinkEvent: Sendable, Hashable {
    /// The port is open with its settings applied.
    case opened
    /// Exactly one per `close()`, delivered after every event the port produced before it.
    case closed
    case received(Data)
    /// The device went away. At most one per open, and never after `.closed`.
    case removed
    /// A POSIX failure: an open failure before `.opened`, otherwise a read or write error.
    case error(code: Int32)
    /// The system close failed; no `.closed` will follow and the port may still be open.
    case closeFailed(code: Int32)
}

extension SerialLinkEvent {
    /// `.removed`, or an error that means the device is gone (EIO, ENXIO).
    public var isDisconnect: Bool {
        switch self {
        case .removed: true
        case .error(let code): code == EIO || code == ENXIO
        case .opened, .closed, .closeFailed, .received: false
        }
    }
}

public protocol SerialLink: Sendable {
    var events: AsyncStream<SerialLinkEvent> { get }
    func open(settings: SerialSettings)
    func close()
    func send(_ data: Data) -> Bool
}

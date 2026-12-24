import Foundation

public enum SerialLinkEvent: Sendable, Hashable {
    case opened
    /// Exactly one per `close()`, delivered after every event the port produced before it.
    case closed
    case received(Data)
    /// The device went away: removal notification, POLLHUP or end of file.
    case removed
    /// A POSIX errno reported by the port.
    case error(code: Int32)
}

extension SerialLinkEvent {
    /// EIO and ENXIO mean the device is gone. ENOTTY is a pty's modem-line noise, not a disconnect.
    public var isDisconnect: Bool {
        switch self {
        case .removed: true
        case .error(let code): code == EIO || code == ENXIO
        case .opened, .closed, .received: false
        }
    }
}

/// The port seen by the adapter, so tests inject bytes and disconnects without hardware.
public protocol SerialLink: Sendable {
    var events: AsyncStream<SerialLinkEvent> { get }
    /// Produces `.opened`, or `.error` if the open fails.
    func open(baudRate: Int)
    func close()
    /// False if the write failed.
    func send(_ data: Data) -> Bool
}

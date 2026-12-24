import Foundation

public enum SerialLinkEvent: Sendable, Hashable {
    case opened
    /// Exactly one per `close()`, delivered after every event the port produced before it.
    case closed
    case received(Data)
    case removed
    case error(code: Int32)
    /// The system close failed; no `.closed` will follow and the port may still be open.
    case closeFailed(code: Int32)
}

extension SerialLinkEvent {
    /// EIO and ENXIO mean the device is gone. ENOTTY is a pty's modem-line noise, not a disconnect.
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

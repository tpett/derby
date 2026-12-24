import Foundation
import ORSSerial

/// Production link over a real `/dev/cu.*` port. A pty cannot be opened through this API.
public final class ORSSerialLink: NSObject, SerialLink, ORSSerialPortDelegate, @unchecked Sendable {
    public let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let port: ORSSerialPort
    private let lock = NSLock()
    private var lifecycle = LinkLifecycle()

    public init?(path: String) {
        guard let port = ORSSerialPort(path: path) else { return nil }
        self.port = port
        (events, continuation) = AsyncStream.makeStream()
        super.init()
        port.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(portsWereDisconnected(_:)),
            name: .ORSSerialPortsWereDisconnected, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        continuation.finish()
    }

    public static var availablePaths: [String] {
        ORSSerialPortManager.shared().availablePorts.map(\.path)
    }

    public func open(baudRate: Int) {
        port.baudRate = NSNumber(value: baudRate)
        apply { $0.requestOpen() }
    }

    public func close() {
        apply { $0.requestClose() }
    }

    public func send(_ data: Data) -> Bool { port.send(data) }

    public func serialPortWasOpened(_ serialPort: ORSSerialPort) {
        apply { $0.portOpened() }
    }

    public func serialPortWasClosed(_ serialPort: ORSSerialPort) {
        apply { $0.portClosed() }
    }

    public func serialPortWasRemovedFromSystem(_ serialPort: ORSSerialPort) {
        apply { $0.portRemoved() }
    }

    public func serialPort(_ serialPort: ORSSerialPort, didReceive data: Data) {
        apply { $0.portReceived(data) }
    }

    public func serialPort(_ serialPort: ORSSerialPort, didEncounterError error: any Error) {
        let nsError = error as NSError
        guard nsError.domain == NSPOSIXErrorDomain else { return }
        let code = Int32(truncatingIfNeeded: nsError.code)
        apply { $0.portError(code: code) }
    }

    /// The lifecycle steps under the lock; port calls run outside it because `open()` blocks on
    /// delegate callbacks delivered on the main thread.
    private func apply(_ step: (inout LinkLifecycle) -> [LinkLifecycle.Effect]) {
        let effects = lock.withLock { step(&lifecycle) }
        for effect in effects {
            switch effect {
            case .openPort: port.open()
            case .closePort: port.close()
            case .emit(let event): continuation.yield(event)
            }
        }
    }

    @objc private func portsWereDisconnected(_ notification: Notification) {
        let ports = notification.userInfo?[ORSDisconnectedSerialPortsKey] as? [ORSSerialPort]
        if ports?.contains(where: { $0.path == port.path }) == true {
            apply { $0.portRemoved() }
        }
    }
}

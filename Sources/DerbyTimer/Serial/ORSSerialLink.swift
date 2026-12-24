import Foundation
import ORSSerial

/// Production link over a real `/dev/cu.*` port. A pty cannot be opened through this API.
public final class ORSSerialLink: NSObject, SerialLink, ORSSerialPortDelegate, @unchecked Sendable {
    public let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let port: ORSSerialPort
    private let lock = NSLock()
    private var closing = false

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
        port.open()
    }

    // ORSSerialPort closes asynchronously: `.closed` waits for its callback, and anything the port
    // reports in between belongs to the old session and is dropped.
    public func close() {
        let pending = lock.withLock {
            closing = port.isOpen
            return closing
        }
        if pending {
            port.close()
        } else {
            continuation.yield(.closed)
        }
    }

    public func send(_ data: Data) -> Bool { port.send(data) }

    public func serialPortWasOpened(_ serialPort: ORSSerialPort) { continuation.yield(.opened) }

    public func serialPortWasClosed(_ serialPort: ORSSerialPort) {
        let requested = lock.withLock {
            defer { closing = false }
            return closing
        }
        continuation.yield(requested ? .closed : .removed)
    }

    public func serialPortWasRemovedFromSystem(_ serialPort: ORSSerialPort) {
        yieldUnlessClosing(.removed)
    }

    public func serialPort(_ serialPort: ORSSerialPort, didReceive data: Data) {
        yieldUnlessClosing(.received(data))
    }

    public func serialPort(_ serialPort: ORSSerialPort, didEncounterError error: any Error) {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain {
            yieldUnlessClosing(.error(code: Int32(truncatingIfNeeded: nsError.code)))
        }
    }

    private func yieldUnlessClosing(_ event: SerialLinkEvent) {
        if !lock.withLock({ closing }) { continuation.yield(event) }
    }

    @objc private func portsWereDisconnected(_ notification: Notification) {
        let ports = notification.userInfo?[ORSDisconnectedSerialPortsKey] as? [ORSSerialPort]
        if ports?.contains(where: { $0.path == port.path }) == true {
            yieldUnlessClosing(.removed)
        }
    }
}

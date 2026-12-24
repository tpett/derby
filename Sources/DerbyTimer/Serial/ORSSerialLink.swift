import Foundation
import ORSSerial

/// Production link over a real `/dev/cu.*` port. A pty cannot be opened through this API.
public final class ORSSerialLink: NSObject, SerialLink, ORSSerialPortDelegate, @unchecked Sendable {
    public let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let port: ORSSerialPort

    /// nil if the system does not list `path` as a serial port.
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

    public func close() {
        port.close()
        continuation.yield(.closed)
    }

    public func send(_ data: Data) -> Bool { port.send(data) }

    public func serialPortWasOpened(_ serialPort: ORSSerialPort) { continuation.yield(.opened) }

    public func serialPortWasClosed(_ serialPort: ORSSerialPort) {}

    public func serialPortWasRemovedFromSystem(_ serialPort: ORSSerialPort) {
        continuation.yield(.removed)
    }

    public func serialPort(_ serialPort: ORSSerialPort, didReceive data: Data) {
        continuation.yield(.received(data))
    }

    public func serialPort(_ serialPort: ORSSerialPort, didEncounterError error: any Error) {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain {
            continuation.yield(.error(code: Int32(truncatingIfNeeded: nsError.code)))
        }
    }

    @objc private func portsWereDisconnected(_ notification: Notification) {
        let ports = notification.userInfo?[ORSDisconnectedSerialPortsKey] as? [ORSSerialPort]
        if ports?.contains(where: { $0.path == port.path }) == true {
            continuation.yield(.removed)
        }
    }
}

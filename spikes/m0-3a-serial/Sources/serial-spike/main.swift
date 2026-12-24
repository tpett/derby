// Spike M0.3a: drive ORSSerialPort against a pty slave, with this process as the "device".
import Darwin
import Foundation
import IOKit
import ORSSerial

// MARK: - Logging (format documented in docs/spikes/m0-3a-serial.md)

let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

func hex(_ data: Data) -> String { data.map { String(format: "%02X", $0) }.joined(separator: " ") }

func ascii(_ data: Data) -> String {
    String(data.map { (0x20..<0x7F).contains($0) ? Character(UnicodeScalar($0)) : "." })
}

/// `<UTC ISO-8601 ms> <rx|tx|evt> <n>B <hex> |<ascii>|`
func logBytes(_ dir: String, _ data: Data) {
    print("\(isoFormatter.string(from: Date())) \(dir) \(data.count)B \(hex(data)) |\(ascii(data))|")
}

func logEvent(_ text: String) { print("\(isoFormatter.string(from: Date())) evt \(text)") }

// MARK: - pty harness

struct Pty {
    var master: Int32
    var slavePath: String

    static func make() -> Pty {
        let m = posix_openpt(O_RDWR | O_NOCTTY)
        precondition(m >= 0 && grantpt(m) == 0 && unlockpt(m) == 0, "pty setup failed")
        let path = String(cString: ptsname(m))
        return Pty(master: m, slavePath: path)
    }

    func write(_ s: [UInt8]) { _ = s.withUnsafeBytes { Darwin.write(master, $0.baseAddress, s.count) } }

    func readAvailable(timeout: TimeInterval = 1) -> Data {
        var fds = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        var out = Data()
        while poll(&fds, 1, Int32(timeout * 1000)) > 0, fds.revents & Int16(POLLIN) != 0 {
            var buf = [UInt8](repeating: 0, count: 256)
            let n = read(master, &buf, buf.count)
            if n <= 0 { break }
            out.append(contentsOf: buf[0..<n])
            fds.revents = 0
            if poll(&fds, 1, 50) <= 0 { break }
        }
        return out
    }

    func termios() -> Darwin.termios {
        var t = Darwin.termios()
        tcgetattr(master, &t)
        return t
    }
}

// MARK: - Delegate

final class Recorder: NSObject, ORSSerialPortDelegate {
    var opened = 0
    var closed = 0
    var removed = 0
    var received = Data()
    var errors: [String] = []

    func serialPortWasOpened(_ p: ORSSerialPort) { opened += 1; logEvent("opened \(p.path)") }
    func serialPortWasClosed(_ p: ORSSerialPort) { closed += 1; logEvent("closed \(p.path)") }
    func serialPortWasRemovedFromSystem(_ p: ORSSerialPort) { removed += 1; logEvent("removed-from-system \(p.path)") }
    func serialPort(_ p: ORSSerialPort, didReceive data: Data) { received.append(data); logBytes("rx", data) }
    func serialPort(_ p: ORSSerialPort, didEncounterError error: Error) {
        let code = "\((error as NSError).domain) \((error as NSError).code)"
        // The modem-line poll fails with ENOTTY every ~10 ms on a pty; log each distinct code once.
        if !errors.contains(code) { logEvent("error (first of this code) \(error)") }
        errors.append(code)
    }
}

// MARK: - Checks

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("\(ok ? "PASS" : "FAIL") \(name) \(detail)")
    if !ok { failures += 1 }
}

func spin(_ seconds: TimeInterval, until cond: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end, !cond() { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
}

// 1. Enumeration
let manager = ORSSerialPortManager.shared()
let listed = manager.availablePorts.map(\.path)
logEvent("availablePorts count=\(listed.count) \(listed)")
check("1 availablePorts callable", true, "(\(listed.count) real ports; a pty is not listed)")

// 2. Open pty slave by path
var pty = Pty.make()
logEvent("pty slave \(pty.slavePath)")
let rec = Recorder()
// ORSSerialPort(path:) only accepts paths that IOKit lists as serial services, so a pty is rejected.
check("2a public init(path:) rejects a pty", ORSSerialPort(path: pty.slavePath) == nil,
    "needs an IOKit serial service; see docs/spikes/m0-3a-serial.md")
// Workaround used for the rest of the spike: init from an arbitrary registry entry (the root),
// then overwrite the private `path` property through KVC. Test-harness only; never ship this.
let rootEntry = IORegistryGetRootEntry(kIOMainPortDefault)
let port = ORSSerialPort(device: rootEntry)!
port.setValue(pty.slavePath, forKey: "path")
port.delegate = rec
port.baudRate = 9600
port.open()
spin(1) { rec.opened == 1 }
check("2 open pty slave by path", port.isOpen && rec.opened == 1)

// 3. rx: harness -> port
pty.write(Array("HELLO 3.001\r\n".utf8))
spin(2) { rec.received.count >= 13 }
check("3 rx bytes logged", rec.received == Data("HELLO 3.001\r\n".utf8), hex(rec.received))
rec.received = Data()
pty.write([0x00, 0xFF, 0x7F, 0x80, 0x0D])  // non-text bytes pass through raw
spin(2) { rec.received.count >= 5 }
check("3b raw binary rx", rec.received == Data([0x00, 0xFF, 0x7F, 0x80, 0x0D]), hex(rec.received))

// 4. tx: port -> harness
let tx = Data("RESET\r\n".utf8)
check("4 send accepted", port.send(tx))
logBytes("tx", tx)
let atMaster = pty.readAvailable()
check("4 tx reaches master", atMaster == tx, hex(atMaster))

// 5. baud and framing
for baud in [9600, 19200, 38400, 57600, 115200] {
    port.baudRate = NSNumber(value: baud)
    let t = pty.termios()
    check("5 baud \(baud)", Int(t.c_ispeed) == baud && Int(t.c_ospeed) == baud, "termios ispeed=\(t.c_ispeed) ospeed=\(t.c_ospeed)")
}
port.numberOfDataBits = 7
port.parity = .even
port.numberOfStopBits = 2
var t = pty.termios()
check("5 framing 7E2", (t.c_cflag & UInt(CSIZE)) == UInt(CS7) && (t.c_cflag & UInt(PARENB)) != 0
    && (t.c_cflag & UInt(PARODD)) == 0 && (t.c_cflag & UInt(CSTOPB)) != 0, "c_cflag=\(String(t.c_cflag, radix: 16))")
port.numberOfDataBits = 8
port.parity = .none
port.numberOfStopBits = 1
t = pty.termios()
check("5 framing 8N1", (t.c_cflag & UInt(CSIZE)) == UInt(CS8) && (t.c_cflag & UInt(PARENB)) == 0
    && (t.c_cflag & UInt(CSTOPB)) == 0, "c_cflag=\(String(t.c_cflag, radix: 16))")

// 6. Close and reopen on the same pty
port.close()
spin(1) { rec.closed == 1 }
check("6 close", !port.isOpen && rec.closed == 1)
port.open()
spin(1) { rec.opened == 2 }
check("6 reopen", port.isOpen && rec.opened == 2)
rec.received = Data()
pty.write(Array("AFTER REOPEN\r\n".utf8))
spin(2) { rec.received.count >= 14 }
check("6 rx after reopen", rec.received == Data("AFTER REOPEN\r\n".utf8), hex(rec.received))

// 7. Unplug: closing the master is the pty equivalent of yanking the cable.
// ORSSerialPort's own removal path (IOKit termination notification, or ENXIO from its modem-line poll)
// does not apply to a pty, so observe what it does report and what a thin watcher can see.
let errorsBefore = Set(rec.errors)
logEvent("closing pty master (simulated unplug)")
close(pty.master)
spin(1)
let errorsAfterUnplug = Set(rec.errors)  // captured before any probe of ours touches the fd
let fd = (port.value(forKey: "fileDescriptor") as? Int32) ?? -1
var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
let polled = poll(&pfd, 1, 0)
let hup = pfd.revents & Int16(POLLHUP) != 0
var probe: UInt8 = 0
let readResult = read(fd, &probe, 1)  // EOF (0) once the master side is gone
logEvent("pty fd=\(fd) poll=\(polled) POLLHUP=\(hup) read=\(readResult)")
let sent = port.send(Data("X".utf8))
logEvent("send after unplug returned \(sent)")
check("7a ORSSerialPort native removal callback NOT fired for pty", rec.removed == 0 && port.isOpen,
    "removed=\(rec.removed) isOpen=\(port.isOpen) errors=\(Set(rec.errors))")
check("7a2 no autonomous error on unplug (silent without a probe)", errorsAfterUnplug == errorsBefore,
    "before=\(errorsBefore) after=\(errorsAfterUnplug)")
check("7a3 send after unplug fails and delegate gets EIO (5)", !sent && rec.errors.contains("NSPOSIXErrorDomain 5"),
    "sent=\(sent)")
check("7b watcher sees disconnect via POLLHUP/EOF on the port fd", hup && readResult == 0, "POLLHUP=\(hup) read=\(readResult)")
if hup { logEvent("DISCONNECT detected (POLLHUP on port fd); app would now close() and start reconnect timer") }
port.close()
spin(1) { rec.closed == 2 }
check("7c close() after disconnect is clean", !port.isOpen && rec.closed == 2)

print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)

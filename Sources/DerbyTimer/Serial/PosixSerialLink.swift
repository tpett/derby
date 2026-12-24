import Darwin
import Dispatch
import Foundation

/// Test seams that make otherwise racy orderings observable.
struct LinkProbe: Sendable {
    enum Phase: Sendable { case entered, finished }
    var directoryEvent: (@Sendable (Phase) -> Void)?
    var writeBlocked: (@Sendable () -> Void)?
    var beforeMonitoring: (@Sendable () -> Void)?
}

/// A `SerialLink` over a `/dev/cu.*` device, using termios and a dedicated read thread.
///
/// The port is opened exclusively. Closing interrupts any blocked write and joins the read thread
/// first, so `.closed` follows every event the port produced.
public final class PosixSerialLink: SerialLink, @unchecked Sendable {
    public let events: AsyncStream<SerialLinkEvent>
    public let path: String

    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let queue = DispatchQueue(label: "derby.serial-link")
    private let writeTimeoutNanoseconds: UInt64
    private let probe: LinkProbe
    private let sessionLock = NSLock()
    private var _session: Session?

    private var session: Session? {
        get { sessionLock.withLock { _session } }
        set { sessionLock.withLock { _session = newValue } }
    }

    /// `writeTimeout` is one deadline for a whole `send`, however slowly the device drains.
    public convenience init(path: String, writeTimeout: Duration = .seconds(1)) {
        self.init(path: path, writeTimeout: writeTimeout, probe: LinkProbe())
    }

    init(path: String, writeTimeout: Duration, probe: LinkProbe) {
        self.probe = probe
        self.path = path
        let parts = writeTimeout.components
        writeTimeoutNanoseconds =
            UInt64(max(parts.seconds, 0)) * 1_000_000_000
            + UInt64(max(parts.attoseconds, 0) / 1_000_000_000)
        (events, continuation) = AsyncStream.makeStream()
    }

    deinit {
        session?.shutDown()
        continuation.finish()
    }

    public func open(settings: SerialSettings) {
        queue.async { [self] in
            guard session == nil else {
                continuation.yield(.error(code: EISCONN))
                return
            }
            do {
                let opened = try Session.open(
                    path: path, settings: settings, writeTimeout: writeTimeoutNanoseconds,
                    probe: probe, continuation: continuation)
                opened.watchDirectory()
                session = opened
                opened.announceOpened()
                opened.startReading()
            } catch let failure as Errno {
                continuation.yield(.error(code: failure.code))
            } catch {
                continuation.yield(.error(code: EIO))
            }
        }
    }

    public func close() {
        queue.async { [self] in
            guard let current = session else {
                continuation.yield(.closed)
                return
            }
            session = nil
            let failure = current.shutDown()
            continuation.yield(failure.map { .closeFailed(code: $0) } ?? .closed)
        }
    }

    public func send(_ data: Data) -> Bool {
        session?.write(data) ?? false
    }
}

struct Errno: Error {
    let code: Int32
    init(_ code: Int32 = errno) { self.code = code }
}

private final class Session: @unchecked Sendable {
    static let readChunk = 4096
    static let standardBauds: Set<Int> = [
        50, 75, 110, 134, 150, 200, 300, 600, 1200, 1800, 2400, 4800, 9600, 19200, 38400, 57600,
        115200, 230400,
    ]
    // _IO('t', 13) and _IOW('T', 2, speed_t): not imported from the C macros.
    static let exclusiveRequest: UInt = 0x2000_740D
    static let releaseRequest: UInt = 0x2000_740E
    static let arbitrarySpeedRequest: UInt = 0x8008_5402

    // A pty ignores TIOCEXCL, so open ports are also tracked here, by resolved path.
    private static let claims = Claims()

    private final class Claims: @unchecked Sendable {
        private let lock = NSLock()
        private var held: Set<String> = []

        func take(_ key: String) -> Bool { lock.withLock { held.insert(key).inserted } }
        func release(_ key: String) { lock.withLock { _ = held.remove(key) } }
    }

    private let path: String
    private let claim: String
    private let fd: Int32
    private let wake: (read: Int32, write: Int32)
    private let original: termios
    private let writeTimeout: UInt64
    private let probe: LinkProbe
    private let writeLock = NSLock()
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let finished = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var removalReported = false
    private var closing = false
    private var announced = false
    private var removalPending = false
    private var watch: (any DispatchSourceFileSystemObject)?

    private init(
        path: String, claim: String, fd: Int32, wake: (Int32, Int32), original: termios,
        writeTimeout: UInt64, probe: LinkProbe,
        continuation: AsyncStream<SerialLinkEvent>.Continuation
    ) {
        self.path = path
        self.claim = claim
        self.fd = fd
        self.wake = wake
        self.original = original
        self.writeTimeout = writeTimeout
        self.probe = probe
        self.continuation = continuation
    }

    static func open(
        path: String, settings: SerialSettings, writeTimeout: UInt64, probe: LinkProbe,
        continuation: AsyncStream<SerialLinkEvent>.Continuation
    ) throws -> Session {
        let fd = Darwin.open(path, O_RDWR | O_NONBLOCK | O_NOCTTY)
        guard fd >= 0 else { throw Errno() }
        let claim =
            realpath(path, nil).map { pointer in
                defer { free(pointer) }
                return String(cString: pointer)
            } ?? path
        guard claims.take(claim) else {
            Darwin.close(fd)
            throw Errno(EBUSY)
        }
        var pipeEnds: [Int32] = [0, 0]
        var original = termios()
        var haveOriginal = false
        do {
            if ioctl(fd, exclusiveRequest) != 0 { throw Errno() }
            if tcgetattr(fd, &original) != 0 { throw Errno() }
            haveOriginal = true
            try apply(settings, to: fd, from: original)
            if pipe(&pipeEnds) != 0 { throw Errno() }
            return Session(
                path: path, claim: claim, fd: fd, wake: (pipeEnds[0], pipeEnds[1]), original: original,
                writeTimeout: writeTimeout, probe: probe, continuation: continuation)
        } catch {
            let code = (error as? Errno)?.code ?? EIO
            if haveOriginal { _ = tcsetattr(fd, TCSANOW, &original) }
            _ = ioctl(fd, releaseRequest)
            Darwin.close(fd)
            claims.release(claim)
            throw Errno(code)
        }
    }

    private static func apply(_ settings: SerialSettings, to fd: Int32, from base: termios) throws {
        guard settings.baudRate > 0, (5...8).contains(settings.dataBits), (1...2).contains(settings.stopBits)
        else { throw Errno(EINVAL) }
        var options = base
        cfmakeraw(&options)
        options.c_cflag &=
            ~tcflag_t(CSIZE | PARENB | PARODD | CSTOPB | CRTSCTS | CDTR_IFLOW | CDSR_OFLOW | CCAR_OFLOW)
        options.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
        options.c_cflag |= tcflag_t(CREAD | CLOCAL)
        switch settings.dataBits {
        case 5: options.c_cflag |= tcflag_t(CS5)
        case 6: options.c_cflag |= tcflag_t(CS6)
        case 7: options.c_cflag |= tcflag_t(CS7)
        default: options.c_cflag |= tcflag_t(CS8)
        }
        switch settings.parity {
        case .none: break
        case .even: options.c_cflag |= tcflag_t(PARENB)
        case .odd: options.c_cflag |= tcflag_t(PARENB | PARODD)
        }
        if settings.stopBits == 2 { options.c_cflag |= tcflag_t(CSTOPB) }
        withUnsafeMutableBytes(of: &options.c_cc) {
            $0[Int(VMIN)] = 0
            $0[Int(VTIME)] = 0
        }
        let standard = standardBauds.contains(settings.baudRate)
        if cfsetspeed(&options, speed_t(standard ? settings.baudRate : 9600)) != 0 { throw Errno() }
        if tcsetattr(fd, TCSANOW, &options) != 0 { throw Errno() }
        var applied = termios()
        if tcgetattr(fd, &applied) != 0 { throw Errno() }
        let framing = tcflag_t(CSIZE | PARENB | PARODD | CSTOPB)
        guard applied.c_cflag & framing == options.c_cflag & framing else { throw Errno(EINVAL) }
        if !standard {
            var speed = speed_t(settings.baudRate)
            if ioctl(fd, arbitrarySpeedRequest, &speed) != 0 { throw Errno() }
        }
    }

    /// Publishes `.opened`, then a removal that monitoring saw before it, so `.opened` is always first.
    func announceOpened() {
        lock.lock()
        defer { lock.unlock() }
        continuation.yield(.opened)
        announced = true
        if removalPending, !removalReported {
            removalReported = true
            continuation.yield(.removed)
        }
    }

    func startReading() {
        let thread = Thread { [self] in
            readLoop()
            finished.signal()
        }
        thread.start()
    }

    /// Stops reading, restores the device's settings and closes it. Returns the errno if `close` failed.
    @discardableResult
    func shutDown() -> Int32? {
        watch?.cancel()
        watch = nil
        lock.withLock { closing = true }
        var byte: UInt8 = 0
        _ = Darwin.write(wake.write, &byte, 1)
        writeLock.withLock {}
        finished.wait()
        var restore = original
        _ = tcsetattr(fd, TCSANOW, &restore)
        _ = ioctl(fd, Self.releaseRequest)
        Darwin.close(wake.read)
        Darwin.close(wake.write)
        let failure = Darwin.close(fd) == 0 ? nil : errno
        Self.claims.release(claim)
        return failure
    }

    func write(_ data: Data) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        let deadline = DispatchTime.now().uptimeNanoseconds &+ writeTimeout
        var remaining = data[...]
        while !remaining.isEmpty {
            if lock.withLock({ closing }) { return false }
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { return false }
            let count = remaining.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                remaining = remaining.dropFirst(count)
            } else if count < 0, errno == EAGAIN || errno == EINTR {
                let milliseconds = Int32(min((deadline - now) / 1_000_000 + 1, 1000))
                var waiting = [
                    pollfd(fd: fd, events: Int16(POLLOUT), revents: 0),
                    pollfd(fd: wake.read, events: Int16(POLLIN), revents: 0),
                ]
                probe.writeBlocked?()
                if poll(&waiting, 2, milliseconds) < 0, errno != EINTR { return false }
                if waiting[1].revents != 0 { return false }
            } else {
                return false
            }
        }
        return true
    }

    private func reportRemoved() {
        lock.lock()
        defer { lock.unlock() }
        guard !closing, !removalReported else { return }
        guard announced else {
            removalPending = true
            return
        }
        removalReported = true
        continuation.yield(.removed)
    }

    private func readLoop() {
        var buffer = [UInt8](repeating: 0, count: Self.readChunk)
        var live = true
        while true {
            var watched = [
                pollfd(fd: wake.read, events: Int16(POLLIN), revents: 0),
                pollfd(fd: fd, events: Int16(POLLIN), revents: 0),
            ]
            if poll(&watched, live ? 2 : 1, -1) < 0 {
                if errno == EINTR { continue }
                return
            }
            if watched[0].revents != 0 { return }
            guard live, watched[1].revents != 0 else { continue }
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                continuation.yield(.received(Data(buffer[0..<count])))
            } else if count < 0, errno == EAGAIN || errno == EINTR {
                continue
            } else {
                live = false
                if count == 0 || SerialFailure(code: errno) == .deviceGone {
                    reportRemoved()
                } else {
                    continuation.yield(.error(code: errno))
                }
            }
        }
    }

    func watchDirectory() {
        probe.beforeMonitoring?()
        let directory = (path as NSString).deletingLastPathComponent
        let directoryFD = Darwin.open(directory, O_EVTONLY)
        guard directoryFD >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: directoryFD, eventMask: .write, queue: .global())
        let target = path
        let probe = probe
        source.setEventHandler { [weak self] in
            probe.directoryEvent?(.entered)
            if access(target, F_OK) != 0 { self?.reportRemoved() }
            probe.directoryEvent?(.finished)
        }
        source.setCancelHandler { Darwin.close(directoryFD) }
        watch = source
        source.resume()
        if access(path, F_OK) != 0 { reportRemoved() }
    }
}

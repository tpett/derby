import Darwin
import Foundation
import Testing

@testable import DerbyTimer

/// One pty pair: the slave path stands in for `/dev/cu.*`, the master for the timer.
private final class Pty: @unchecked Sendable {
    let master: Int32
    let path: String

    private let heldSlave: Int32?

    /// The kernel resets a pty's settings when its slave is first opened, so tests that preset
    /// attributes keep a slave open the way a real device's settings persist.
    init(holdingSlave: Bool = false) throws {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        try #require(openpty(&master, &slave, &name, nil, nil) == 0)
        heldSlave = holdingSlave ? slave : nil
        if !holdingSlave { close(slave) }
        self.master = master
        path = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    deinit {
        closeMaster()
        if let heldSlave { close(heldSlave) }
    }

    private var masterOpen = true

    func closeMaster() {
        if masterOpen { close(master) }
        masterOpen = false
    }

    func write(_ bytes: [UInt8]) {
        _ = Darwin.write(master, bytes, bytes.count)
    }

    func readAvailable(count: Int) -> [UInt8] {
        var collected: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 256)
        while collected.count < count {
            var watched = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            guard poll(&watched, 1, 5000) > 0 else { break }
            let got = read(master, &buffer, buffer.count)
            if got <= 0 { break }
            collected += buffer[0..<got]
        }
        return collected
    }

    func setAttributes(_ change: (inout termios) -> Void) {
        var value = attributes
        change(&value)
        tcsetattr(master, TCSANOW, &value)
    }

    var attributes: termios {
        var value = Darwin.termios()
        tcgetattr(master, &value)
        return value
    }
}

private actor Collector {
    private(set) var events: [SerialLinkEvent] = []
    private var waiters: [(id: Int, check: ([SerialLinkEvent]) -> Bool, resume: CheckedContinuation<Void, Never>)] = []
    private var nextID = 0

    init(_ link: some SerialLink) {
        let stream = link.events
        Task { [weak self] in
            for await event in stream { await self?.append(event) }
        }
    }

    private func append(_ event: SerialLinkEvent) {
        events.append(event)
        let ready = waiters.filter { $0.check(events) }
        waiters.removeAll { waiter in ready.contains { $0.id == waiter.id } }
        for waiter in ready { waiter.resume.resume() }
    }

    /// Waits for a condition; a watchdog releases a hung wait so a failure reads as a failure.
    func until(_ check: @escaping @Sendable ([SerialLinkEvent]) -> Bool) async {
        if check(events) { return }
        nextID += 1
        let id = nextID
        let watchdog = Task { [weak self] in
            try await Task.sleep(for: .seconds(10))
            await self?.release(id)
        }
        await withCheckedContinuation { waiters.append((id, check, $0)) }
        watchdog.cancel()
    }

    private func release(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).resume.resume()
    }

    func received() -> [UInt8] {
        events.reduce(into: []) { if case .received(let data) = $1 { $0 += data } }
    }

    func nonReceived() -> [SerialLinkEvent] {
        events.filter { if case .received = $0 { false } else { true } }
    }
}

private func receivedCount(_ events: [SerialLinkEvent]) -> Int {
    events.reduce(0) { if case .received(let data) = $1 { $0 + data.count } else { $0 } }
}

@Test func bytesFromTheDeviceArriveUnchangedIncludingControlBytes() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let wire: [UInt8] = [0x00, 0xFF, 0x7F, 0x80, 0x0D, 0x0A, 0x03, 0x11]
    pty.write(wire)
    await collector.until { receivedCount($0) >= wire.count }
    #expect(await collector.received() == wire)
    link.close()
}

@Test func sendReachesTheDeviceUnchanged() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let command = Data([0x72, 0x0D, 0x00, 0xFF])
    #expect(link.send(command))
    #expect(pty.readAvailable(count: command.count) == Array(command))
    link.close()
}

@Test func sendBeforeOpenFails() throws {
    let pty = try Pty()
    #expect(!PosixSerialLink(path: pty.path).send(Data([1])))
}

@Test(arguments: [
    SerialSettings(baudRate: 9600, dataBits: 8, parity: .none, stopBits: 1),
    SerialSettings(baudRate: 19200, dataBits: 7, parity: .even, stopBits: 2),
    SerialSettings(baudRate: 115200, dataBits: 8, parity: .odd, stopBits: 1),
    SerialSettings(baudRate: 4800, dataBits: 6, parity: .none, stopBits: 2),
])
func theFullSerialSettingsReachTheTty(settings: SerialSettings) async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: settings)
    await collector.until { $0.contains(.opened) }
    var applied = pty.attributes
    let size: [Int: tcflag_t] = [5: tcflag_t(CS5), 6: tcflag_t(CS6), 7: tcflag_t(CS7), 8: tcflag_t(CS8)]
    #expect(applied.c_cflag & tcflag_t(CSIZE) == size[settings.dataBits])
    #expect((applied.c_cflag & tcflag_t(PARENB) != 0) == (settings.parity != .none))
    #expect((applied.c_cflag & tcflag_t(PARODD) != 0) == (settings.parity == .odd))
    #expect((applied.c_cflag & tcflag_t(CSTOPB) != 0) == (settings.stopBits == 2))
    #expect(applied.c_cflag & tcflag_t(CRTSCTS) == 0)
    #expect(applied.c_cflag & tcflag_t(CLOCAL) != 0)
    #expect(cfgetispeed(&applied) == speed_t(settings.baudRate))
    #expect(applied.c_lflag & tcflag_t(ICANON | ECHO | ISIG) == 0)
    #expect(applied.c_iflag & tcflag_t(ICRNL | INLCR | IXON | IXOFF) == 0)
    link.close()
}

@Test func unusableSettingsFailTheOpenWithEINVALAndLeaveThePortClosed() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings(baudRate: 9600, dataBits: 9))
    await collector.until { !$0.isEmpty }
    link.close()
    await collector.until { $0.count == 2 }
    #expect(await collector.events == [.error(code: EINVAL), .closed])
    let retry = PosixSerialLink(path: pty.path)
    let retryEvents = Collector(retry)
    retry.open(settings: SerialSettings())
    await retryEvents.until { !$0.isEmpty }
    #expect(await retryEvents.events == [.opened])
    retry.close()
}

@Test func aMissingDeviceFailsWithENOENT() async {
    let link = PosixSerialLink(path: "/dev/cu.derby-absent")
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { !$0.isEmpty }
    #expect(await collector.events == [.error(code: ENOENT)])
}

@Test func aSecondLinkCannotOpenAPortThatIsAlreadyOpen() async throws {
    let pty = try Pty()
    let first = PosixSerialLink(path: pty.path)
    let firstEvents = Collector(first)
    first.open(settings: SerialSettings())
    await firstEvents.until { $0.contains(.opened) }
    let second = PosixSerialLink(path: pty.path)
    let secondEvents = Collector(second)
    second.open(settings: SerialSettings())
    await secondEvents.until { !$0.isEmpty }
    #expect(await secondEvents.events == [.error(code: EBUSY)])
    pty.write([0x41])
    await firstEvents.until { receivedCount($0) == 1 }
    #expect(await firstEvents.received() == [0x41])
    first.close()
}

@Test func closeReportsClosedAfterEveryByteReceivedBeforeIt() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    pty.write(Array("ABCDEFGH".utf8))
    await collector.until { receivedCount($0) == 8 }
    link.close()
    await collector.until { $0.last == .closed }
    #expect(await collector.received() == Array("ABCDEFGH".utf8))
    #expect(await collector.nonReceived() == [.opened, .closed])
}

@Test func closeWithoutAnOpenPortStillReportsClosedOnce() async {
    let link = PosixSerialLink(path: "/dev/cu.derby-absent")
    let collector = Collector(link)
    link.close()
    await collector.until { !$0.isEmpty }
    #expect(await collector.events == [.closed])
}

@Test func aClosedPortReopensAndTheDeviceSettingsAreRestoredOnClose() async throws {
    let pty = try Pty()
    let before = pty.attributes
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings(baudRate: 19200, dataBits: 7, parity: .even, stopBits: 2))
    await collector.until { $0.contains(.opened) }
    link.close()
    await collector.until { $0.contains(.closed) }
    #expect(pty.attributes.c_cflag == before.c_cflag)
    link.open(settings: SerialSettings())
    await collector.until { $0.count == 3 }
    pty.write([0x42])
    await collector.until { receivedCount($0) == 1 }
    #expect(await collector.nonReceived() == [.opened, .closed, .opened])
    link.close()
}

@Test func theDeviceGoingAwayReportsRemovedOnceAndTheLinkStillCloses() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    pty.closeMaster()
    await collector.until { $0.contains(.removed) }
    link.close()
    await collector.until { $0.contains(.closed) }
    #expect(await collector.nonReceived() == [.opened, .removed, .closed])
    #expect(!link.send(Data([1])))
}

@Test func aDeviceNodeThatDisappearsFromItsDirectoryReportsRemoved() async throws {
    let pty = try Pty()
    let directory = FileManager.default.temporaryDirectory.appending(
        path: "derby-link-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let node = directory.appending(path: "cu.fake")
    try FileManager.default.createSymbolicLink(atPath: node.path, withDestinationPath: pty.path)
    let link = PosixSerialLink(path: node.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    try FileManager.default.removeItem(at: node)
    await collector.until { $0.contains(.removed) }
    #expect(await collector.nonReceived() == [.opened, .removed])
    link.close()
}

@Test(arguments: [
    (EBUSY, SerialFailure.busy), (ENOENT, .missing), (EACCES, .notPermitted), (EINVAL, .unsupportedSettings),
    (EIO, .deviceGone), (ENXIO, .deviceGone), (ENODEV, .deviceGone), (EDOM, .other(code: EDOM)),
])
func serialFailuresAreClassifiedByErrno(code: Int32, failure: SerialFailure) {
    #expect(SerialFailure(code: code) == failure)
}

@Test func everyFailureHasItsOwnRemediationText() {
    let all: [SerialFailure] = [.busy, .missing, .notPermitted, .unsupportedSettings, .deviceGone, .other(code: 7)]
    #expect(Set(all.map(\.message)).count == all.count)
}

@Test func aProfileAdapterOverTheRealLinkParsesResultsAndReportsAnUnplug() async throws {
    let pty = try Pty()
    let adapter = try SerialTimerAdapter(
        link: PosixSerialLink(path: pty.path), profile: BuiltInTimerProfiles.fastTrack)
    let reader = EventReader(adapter)
    try await adapter.connect()
    #expect(await reader.next(1) == [.connected(model: nil)])
    let wire = Data("A=3.001! B=3.002\" C=0.000\r\n".utf8)
    pty.write(Array(wire))
    #expect(
        await reader.next(2) == [
            .raw(direction: .inbound, bytes: wire),
            .result([
                LaneResult(lane: 1, time: 3_001_000, place: 1),
                LaneResult(lane: 2, time: 3_002_000, place: 2),
                LaneResult(lane: 3, time: nil, place: nil),
            ]),
        ])
    pty.closeMaster()
    #expect(await reader.next(1) == [.disconnected(reason: "Device removed")])
    await adapter.disconnect()
}

@Test func everyFlowControlFlagIsClearedEvenWhenTheDeviceStartedWithThem() async throws {
    let pty = try Pty(holdingSlave: true)
    pty.setAttributes {
        $0.c_cflag |= tcflag_t(CRTSCTS | CDTR_IFLOW | CDSR_OFLOW | CCAR_OFLOW)
        $0.c_iflag |= tcflag_t(IXON | IXOFF | IXANY)
    }
    let before = pty.attributes
    try #require(before.c_iflag & tcflag_t(IXON | IXOFF | IXANY) != 0)
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let applied = pty.attributes
    #expect(applied.c_cflag & tcflag_t(CRTSCTS | CDTR_IFLOW | CDSR_OFLOW | CCAR_OFLOW) == 0)
    #expect(applied.c_iflag & tcflag_t(IXON | IXOFF | IXANY) == 0)
    link.close()
}

@Test func aFailureAfterConfigurationRestoresTheOriginalSettingsAndKeepsTheErrno() async throws {
    let pty = try Pty(holdingSlave: true)
    pty.setAttributes {
        $0.c_cflag |= tcflag_t(CRTSCTS)
        $0.c_iflag |= tcflag_t(IXOFF)
    }
    let before = pty.attributes
    let link = PosixSerialLink(path: pty.path)
    let collector = Collector(link)
    link.open(settings: SerialSettings(baudRate: 12345, dataBits: 7, parity: .even, stopBits: 2))
    await collector.until { !$0.isEmpty }
    let events = await collector.events
    guard case .error(let code) = events.first else {
        Issue.record("expected the nonstandard baud to fail on a pty, got \(events)")
        return
    }
    #expect(code != 0)
    let after = pty.attributes
    #expect(after.c_cflag == before.c_cflag)
    #expect(after.c_iflag == before.c_iflag)
    // The kernel raises PENDIN itself after any tcsetattr.
    #expect(after.c_lflag & ~tcflag_t(PENDIN) == before.c_lflag & ~tcflag_t(PENDIN))
    #expect(after.c_oflag == before.c_oflag)
}

private final class Gate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    func signal() { semaphore.signal() }
    func wait() async { await Task.detached { self.semaphore.wait() }.value }
    func waitBlocking() { semaphore.wait() }
}

private final class FirstOnly: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false
    func take() -> Bool {
        lock.withLock {
            defer { taken = true }
            return !taken
        }
    }
}

private struct SymlinkedPort {
    let pty: Pty
    let directory: URL
    let node: URL

    init() throws {
        pty = try Pty()
        directory = FileManager.default.temporaryDirectory.appending(
            path: "derby-node-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        node = directory.appending(path: "cu.fake")
        try FileManager.default.createSymbolicLink(atPath: node.path, withDestinationPath: pty.path)
    }

    func removeNode() throws { try FileManager.default.removeItem(at: node) }
    func cleanUp() { try? FileManager.default.removeItem(at: directory) }
}

private func bounded<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: .seconds(5))
            return nil
        }
        defer { group.cancelAll() }
        return await group.next() ?? nil
    }
}

@Test func aNodeRemovedTheMomentOpenedIsPublishedIsStillReported() async throws {
    for _ in 0..<20 {
        let port = try SymlinkedPort()
        defer { port.cleanUp() }
        let link = PosixSerialLink(path: port.node.path)
        let collector = Collector(link)
        link.open(settings: SerialSettings())
        await collector.until { $0.contains(.opened) }
        try port.removeNode()
        await collector.until { $0.contains(.removed) }
        #expect(await collector.events == [.opened, .removed])
        link.close()
        await collector.until { $0.contains(.closed) }
    }
}

@Test func aNodeAlreadyGoneWhenMonitoringStartsIsReportedAfterOpened() async throws {
    let port = try SymlinkedPort()
    defer { port.cleanUp() }
    let removeOnOpen = FirstOnly()
    let probe = LinkProbe(beforeMonitoring: {
        if removeOnOpen.take() { try? port.removeNode() }
    })
    let link = PosixSerialLink(path: port.node.path, writeTimeout: .seconds(1), probe: probe)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.removed) }
    #expect(await collector.events == [.opened, .removed])
    link.close()
}

@Test func aWatchCallbackRunningDuringCloseCannotPublishRemovedAfterClosed() async throws {
    let port = try SymlinkedPort()
    defer { port.cleanUp() }
    let entered = Gate()
    let release = Gate()
    let finished = Gate()
    let first = FirstOnly()
    let probe = LinkProbe(directoryEvent: { phase in
        switch phase {
        case .entered:
            if first.take() {
                entered.signal()
                release.waitBlocking()
            }
        case .finished: finished.signal()
        }
    })
    let link = PosixSerialLink(path: port.node.path, writeTimeout: .seconds(1), probe: probe)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    try port.removeNode()
    await entered.wait()
    link.close()
    await collector.until { $0.contains(.closed) }
    release.signal()
    await finished.wait()
    link.close()
    await collector.until { $0.filter { $0 == .closed }.count == 2 }
    #expect(await collector.nonReceived() == [.opened, .closed, .closed])
}

@Test func closeInterruptsASendBlockedOnAFullOutputBuffer() async throws {
    let pty = try Pty()
    let blocked = Gate()
    let probe = LinkProbe(writeBlocked: { blocked.signal() })
    let link = PosixSerialLink(path: pty.path, writeTimeout: .seconds(60), probe: probe)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let sending = Task.detached { link.send(Data(repeating: 0x55, count: 1 << 20)) }
    await blocked.wait()
    link.close()
    #expect(await bounded { await sending.value } == false)
    await collector.until { $0.contains(.closed) }
    #expect(await collector.nonReceived() == [.opened, .closed])
}

@Test func closeIsNotBlockedBySendToADeviceThatDrainsOneByteAtATime() async throws {
    let pty = try Pty()
    let blocked = Gate()
    let probe = LinkProbe(writeBlocked: { blocked.signal() })
    let link = PosixSerialLink(path: pty.path, writeTimeout: .seconds(60), probe: probe)
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let finished = LockedFlag()
    Thread {
        var byte = [UInt8](repeating: 0, count: 1)
        while !finished.isSet {
            _ = read(pty.master, &byte, 1)
            usleep(2_000)
        }
    }.start()
    let sending = Task.detached { link.send(Data(repeating: 0x55, count: 1 << 22)) }
    await blocked.wait()
    link.close()
    #expect(await bounded { await sending.value } == false)
    finished.set()
    await collector.until { $0.contains(.closed) }
}

@Test func theWriteTimeoutIsOneDeadlineNotRestartedByASlowReader() async throws {
    let pty = try Pty()
    let link = PosixSerialLink(path: pty.path, writeTimeout: .milliseconds(300))
    let collector = Collector(link)
    link.open(settings: SerialSettings())
    await collector.until { $0.contains(.opened) }
    let finished = LockedFlag()
    let drainer = Thread {
        var byte = [UInt8](repeating: 0, count: 1)
        while !finished.isSet {
            _ = read(pty.master, &byte, 1)
            usleep(5_000)
        }
    }
    drainer.start()
    let sent = await Task.detached { link.send(Data(repeating: 0x55, count: 1 << 22)) }.value
    finished.set()
    #expect(!sent)
    link.close()
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

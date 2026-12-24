import DerbyCore
import DerbyEngine
import DerbyStore
import DerbyTimer
import Foundation
import Observation
import XCTest

@testable import DerbyApp

struct StubTimerFailure: Error {}

actor Latch {
    private var entered = false
    private var enteredWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]
    private var released = false
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        entered = true
        for waiter in enteredWaiters.values { waiter.resume(returning: true) }
        enteredWaiters = [:]
        if released { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    /// A timeout also releases the latch so the gated worker does not outlive the failed test.
    func enteredWithin(_ timeout: Duration) async -> Bool {
        if entered { return true }
        let id = UUID()
        let timer = Task {
            try? await Task.sleep(for: timeout)
            self.expire(id)
        }
        let didEnter = await withCheckedContinuation { enteredWaiters[id] = $0 }
        timer.cancel()
        if !didEnter { release() }
        return didEnter
    }

    func waitUntilEntered(
        _ what: String = "the stubbed operation to start", timeout: Duration = BoundedWait.defaultTimeout,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        if await !enteredWithin(timeout) {
            XCTFail(WaitTimeout(what: what, timeout: timeout).description, file: file, line: line)
        }
    }

    func release() {
        released = true
        for waiter in releaseWaiters { waiter.resume() }
        releaseWaiters = []
    }

    private func expire(_ id: UUID) {
        enteredWaiters.removeValue(forKey: id)?.resume(returning: false)
    }
}

actor StubTimer: TimerAdapter {
    nonisolated let events: AsyncStream<TimerEvent>
    nonisolated let supportsForceEnd = true
    private let continuation: AsyncStream<TimerEvent>.Continuation
    private var connectError: (any Error)?
    private let latch: Latch?
    private let resetLatch: Latch?
    private let onConnect: [TimerEvent]
    private(set) var calls: [String] = []

    init(
        connectError: (any Error)? = nil, latch: Latch? = nil, resetLatch: Latch? = nil,
        onConnect: [TimerEvent] = []
    ) {
        (events, continuation) = AsyncStream.makeStream()
        self.connectError = connectError
        self.latch = latch
        self.resetLatch = resetLatch
        self.onConnect = onConnect
    }

    func connect() async throws {
        calls.append("connect")
        if let latch { await latch.enter() }
        if let connectError { throw connectError }
        for event in onConnect { continuation.yield(event) }
    }

    func disconnect() async { calls.append("disconnect") }
    func reset() async throws {
        calls.append("reset")
        if let resetLatch { await resetLatch.enter() }
    }
    func arm(lanes: Set<Int>) async throws { calls.append("arm") }
    func forceEnd() async throws { calls.append("forceEnd") }

    func emit(_ event: TimerEvent) { continuation.yield(event) }
    func failConnects(with error: (any Error)?) { connectError = error }
}

@MainActor
final class StubSource {
    private(set) var latest: StubTimer?

    func make() -> StubTimer {
        let stub = StubTimer()
        latest = stub
        return stub
    }
}

@MainActor
final class ManualScheduler: TimerScheduler {
    private struct Entry {
        let id: Int
        let due: Int
        let action: @MainActor () async -> Void
    }

    private var now = 0
    private var nextID = 0
    private var entries: [Entry] = []
    private(set) var cancelCount = 0

    var pendingDelays: [Int] { entries.map { $0.due - now }.sorted() }

    func schedule(
        afterSeconds seconds: Int, _ action: @escaping @MainActor () async -> Void
    ) -> TimerScheduledTask {
        nextID += 1
        let id = nextID
        entries.append(Entry(id: id, due: now + seconds, action: action))
        return TimerScheduledTask { [weak self] in
            self?.cancelCount += 1
            self?.entries.removeAll { $0.id == id }
        }
    }

    func advance(seconds: Int) async {
        let target = now + seconds
        while let next = entries.filter({ $0.due <= target }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            entries.removeAll { $0.id == next.id }
            now = max(now, next.due)
            await next.action()
        }
        now = target
    }
}

/// For conditions Observation cannot see, such as a store row or a link's call count.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<50_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

final class RecordingLogWriter: TimerLogWriting, @unchecked Sendable {
    struct Failure: Error {}

    private let lock = NSLock()
    private var storedWrites: [(text: String, url: URL)] = []
    var failing = false

    var writes: [(text: String, url: URL)] { lock.withLock { storedWrites } }

    func write(_ text: String, to url: URL) throws {
        if failing { throw Failure() }
        lock.withLock { storedWrites.append((text, url)) }
    }
}

extension SettingsFixture {
    @discardableResult
    func addHeat(status: HeatStatus, sequence: Int = 1) throws -> Int64 {
        let id = try store.perform("seed-heat", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "all", sequence: sequence, kind: .scheduled, counts: true,
                status: status, scheduleID: nil)
            return try tx.insert(&heat)
        }
        try engine.reload()
        return id
    }

    func appendLog(_ count: Int, from start: Int = 0) throws {
        for index in start..<(start + count) {
            try store.appendTimerLog(
                at: Timestamp(microsecondsSinceEpoch: Int64(index)), direction: .rx,
                bytes: Data([UInt8(index % 256)]))
        }
    }
}

@MainActor
func makeHub(
    _ f: SettingsFixture, scheduler: ManualScheduler = ManualScheduler(),
    adapters: @escaping @MainActor (TimerChoice) -> (any TimerAdapter)? = { choice in
        choice == .simulator ? SimulatorTimer() : nil
    }
) -> TimerHub {
    TimerHub(engine: f.engine, scheduler: scheduler, makeAdapter: adapters)
}

@MainActor
func makeModel(
    _ hub: TimerHub, writer: RecordingLogWriter = RecordingLogWriter(),
    ports: any SerialPortListing = FixedPorts(names: [])
) -> TimerScreenModel {
    TimerScreenModel(hub: hub, logWriter: writer, ports: ports)
}

struct FixedPorts: SerialPortListing {
    let names: [String]
    var systemNames: [String] = []
    func portNames(includeSystem: Bool) -> [String] { includeSystem ? (names + systemNames).sorted() : names }
}

final class ScriptedSerialLink: SerialLink, @unchecked Sendable {
    let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let lock = NSLock()
    private var _opens: [SerialSettings] = []
    private var _closes = 0
    private var _sent: [Data] = []
    private var _openError: Int32?

    init() { (events, continuation) = AsyncStream.makeStream() }

    var opens: [SerialSettings] { lock.withLock { _opens } }
    var closes: Int { lock.withLock { _closes } }

    func failOpens(with code: Int32?) { lock.withLock { _openError = code } }
    func inject(_ event: SerialLinkEvent) { continuation.yield(event) }
    func inject(_ text: String) { continuation.yield(.received(Data(text.utf8))) }

    func open(settings: SerialSettings) {
        let failure = lock.withLock {
            _opens.append(settings)
            return _openError
        }
        continuation.yield(failure.map { .error(code: $0) } ?? .opened)
    }

    func close() {
        lock.withLock { _closes += 1 }
        continuation.yield(.closed)
    }

    func send(_ data: Data) -> Bool {
        lock.withLock { _sent.append(data) }
        return true
    }
}

@MainActor
final class LinkSource {
    private(set) var paths: [String] = []
    private(set) var latest: ScriptedSerialLink?

    func make(_ path: String) -> ScriptedSerialLink {
        paths.append(path)
        let link = ScriptedSerialLink()
        latest = link
        return link
    }
}

@MainActor
func makeUSBHub(
    _ f: SettingsFixture, source: LinkSource, scheduler: ManualScheduler = ManualScheduler(),
    profile: TimerProfile? = BuiltInTimerProfiles.fastTrack, port: String? = "/dev/cu.usbserial-1"
) throws -> TimerHub {
    if let profile { try f.engine.updateTimerSettings { $0.profile = profile } }
    let hub = TimerHub(engine: f.engine, scheduler: scheduler, makeLink: { source.make($0) })
    if let port { hub.selectSerialPort(port) }
    return hub
}

import Foundation

public enum SerialAdapterError: Error, Equatable, Sendable {
    case notConnected
    case sendFailed
    case openFailed(code: Int32)
    case connectionInProgress
    case closeFailed(code: Int32)
}

public actor SerialTimerAdapter: TimerAdapter {
    public nonisolated let events: AsyncStream<TimerEvent>
    public nonisolated let supportsForceEnd: Bool

    private enum State {
        case idle
        case connecting(CheckedContinuation<Void, any Error>)
        case connected
        case closing
        case closeFailed(Int32)
    }

    private let continuation: AsyncStream<TimerEvent>.Continuation
    private let link: any SerialLink
    private let settings: SerialSettings
    private let log: (any TimerLogSink)?
    private let now: @Sendable () -> Date
    private var parser: any TimerParser
    private var state = State.idle
    private var closeWaiters: [CheckedContinuation<Void, any Error>] = []
    private var loggedErrorCodes: Set<Int32> = []
    private var pump: Task<Void, Never>?

    public init(
        link: any SerialLink, parser: some TimerParser, settings: SerialSettings,
        log: (any TimerLogSink)? = nil, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        (events, continuation) = AsyncStream.makeStream()
        self.link = link
        self.parser = parser
        self.settings = settings
        self.log = log
        self.now = now
        supportsForceEnd = parser.forceEndCommand != nil
    }

    public init(
        link: any SerialLink, profile: TimerProfile, log: (any TimerLogSink)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        self.init(
            link: link, parser: try ProfileTimerParser(profile: profile), settings: profile.serial,
            log: log, now: now)
    }

    deinit { pump?.cancel() }

    public func connect() async throws {
        if case .closing = state {
            try await withCheckedThrowingContinuation { closeWaiters.append($0) }
        }
        switch state {
        case .closeFailed(let code): throw SerialAdapterError.closeFailed(code: code)
        case .connected: return
        case .connecting, .closing: throw SerialAdapterError.connectionInProgress
        case .idle: break
        }
        startPumpIfNeeded()
        loggedErrorCodes = []
        try await withCheckedThrowingContinuation { pending in
            state = .connecting(pending)
            link.open(settings: settings)
        }
    }

    public func disconnect() async {
        switch state {
        case .connected: drop(reason: nil)
        case .connecting: failOpen(code: ECANCELED)
        case .idle, .closing, .closeFailed: break
        }
    }

    public func reset() async throws {
        parser.discardPartialInput()
        try transmit(parser.resetCommand)
    }

    public func arm(lanes: Set<Int>) async throws {
        parser.discardPartialInput()
        try transmit(parser.armCommand(lanes: lanes))
    }

    public func forceEnd() async throws {
        guard supportsForceEnd else { return }
        try transmit(parser.forceEndCommand)
    }

    private func startPumpIfNeeded() {
        guard pump == nil else { return }
        let stream = link.events
        pump = Task { [weak self] in
            for await event in stream {
                await self?.handle(event)
            }
        }
    }

    private func transmit(_ data: Data?) throws {
        guard case .connected = state else { throw SerialAdapterError.notConnected }
        guard let data else { return }
        if !sendAndRecord(data) {
            drop(reason: "Write failed")
            throw SerialAdapterError.sendFailed
        }
    }

    private func sendAndRecord(_ data: Data) -> Bool {
        let sent = link.send(data)
        record(.outbound, data)
        return sent
    }

    private func handle(_ event: SerialLinkEvent) {
        if case .received(let bytes) = event {
            receive(bytes)
            return
        }
        switch (state, event) {
        case (.closing, .closed):
            state = .idle
            logEvent("closed")
            let waiters = closeWaiters
            closeWaiters = []
            for waiter in waiters { waiter.resume() }
        case (.closing, .closeFailed(let code)):
            state = .closeFailed(code)
            logEvent("close failed errno=\(code)")
            let waiters = closeWaiters
            closeWaiters = []
            for waiter in waiters { waiter.resume(throwing: SerialAdapterError.closeFailed(code: code)) }
        case (.closeFailed, .closed):
            state = .idle
            logEvent("closed")
        case (.closing, _), (.idle, _), (.closeFailed, _):
            return
        case (.connecting(let pending), .opened):
            state = .connected
            parser.discardPartialInput()
            logEvent(TimerLog.openedEvent)
            continuation.yield(.connected(model: nil))
            if let command = parser.connectCommand, !sendAndRecord(command) {
                drop(reason: "Write failed")
                pending.resume(throwing: SerialAdapterError.sendFailed)
                return
            }
            pending.resume()
        case (.connecting, .removed):
            failOpen(code: ENODEV)
        case (.connecting, .error(let code)):
            if code == ENOTTY { logErrorOnce(code) } else { failOpen(code: code) }
        case (.connected, .removed):
            drop(reason: "Device removed")
        case (.connected, .error(let code)):
            if event.isDisconnect {
                drop(reason: "I/O error \(code)")
            } else {
                logErrorOnce(code)
            }
        case (.connected, .opened), (.connecting, .closed), (.connected, .closed),
            (.connecting, .closeFailed), (.connected, .closeFailed), (_, .received):
            return
        }
    }

    private func receive(_ bytes: Data) {
        record(.inbound, bytes)
        guard case .connected = state else { return }
        for event in parser.feed(bytes) {
            switch event {
            case .model(let name): continuation.yield(.connected(model: name))
            case .gateOpened: continuation.yield(.gateOpened)
            case .result(let lanes): continuation.yield(.result(lanes))
            }
        }
        for diagnostic in parser.takeDiagnostics() { continuation.yield(.unreadable(diagnostic.message)) }
    }

    private func drop(reason: String?) {
        state = .closing
        logEvent("disconnected \(reason ?? "by request")")
        link.close()
        continuation.yield(.disconnected(reason: reason))
    }

    private func failOpen(code: Int32) {
        guard case .connecting(let pending) = state else { return }
        state = .closing
        logEvent("open failed errno=\(code)")
        link.close()
        pending.resume(throwing: SerialAdapterError.openFailed(code: code))
    }

    private func record(_ direction: Direction, _ data: Data) {
        log?.write(TimerLog.line(direction, data, at: now()))
        continuation.yield(.raw(direction: direction, bytes: data))
    }

    private func logErrorOnce(_ code: Int32) {
        if loggedErrorCodes.insert(code).inserted { logEvent("error errno=\(code)") }
    }

    private func logEvent(_ text: String) {
        log?.write(TimerLog.eventLine(text, at: now()))
    }
}

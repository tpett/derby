import Foundation

/// Collects inbound bytes from a link so an operator can test a profile against what the timer really sends.
public actor RawCapture {
    public enum State: Equatable, Sendable {
        case idle, opening, capturing, stopped
        case failed(code: Int32)
    }

    public static let defaultLimit = 1 << 20

    public private(set) var state = State.idle
    public private(set) var bytes = Data()
    public private(set) var isTruncated = false

    private let link: any SerialLink
    private let limit: Int
    private var pump: Task<Void, Never>?

    public init(link: any SerialLink, limit: Int = RawCapture.defaultLimit) {
        self.link = link
        self.limit = limit
    }

    deinit { pump?.cancel() }

    public func start(settings: SerialSettings) {
        switch state {
        case .opening, .capturing: return
        case .idle, .stopped, .failed: break
        }
        state = .opening
        let stream = link.events
        pump = Task { [weak self] in
            for await event in stream { await self?.handle(event) }
        }
        link.open(settings: settings)
    }

    public func stop() {
        switch state {
        case .opening, .capturing, .failed: link.close()
        case .idle, .stopped: break
        }
        pump?.cancel()
        pump = nil
        state = .stopped
    }

    public func clear() {
        bytes = Data()
        isTruncated = false
    }

    private func handle(_ event: SerialLinkEvent) {
        switch (state, event) {
        case (.opening, .opened): state = .capturing
        case (.opening, .error(let code)) where code != ENOTTY:
            state = .failed(code: code)
            link.close()
        case (.opening, .removed), (.capturing, .removed):
            state = .failed(code: ENODEV)
            link.close()
        case (.capturing, .error) where event.isDisconnect:
            if case .error(let code) = event { state = .failed(code: code) }
            link.close()
        case (.capturing, .received(let data)), (.opening, .received(let data)):
            let room = max(limit - bytes.count, 0)
            bytes.append(data.prefix(room))
            if data.count > room { isTruncated = true }
        default: break
        }
    }
}

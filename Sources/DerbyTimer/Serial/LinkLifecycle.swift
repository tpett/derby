import Foundation

/// Sequences open, close and removal for a port whose close completes in a later callback.
/// Every open ends in exactly one close callback, so `.closed` waits for it and nothing
/// from the old session leaks into the next one.
struct LinkLifecycle {
    enum Effect: Equatable {
        case openPort
        case closePort
        case emit(SerialLinkEvent)
    }

    private enum Phase {
        case idle
        case opening(closeWanted: Bool)
        case open(removalReported: Bool)
        case closing
        case stuck(code: Int32)
    }

    private var phase = Phase.idle

    mutating func requestOpen() -> [Effect] {
        switch phase {
        case .idle:
            phase = .opening(closeWanted: false)
            return [.openPort]
        case .stuck(let code):
            return [.emit(.error(code: code))]
        case .opening, .open, .closing:
            return []
        }
    }

    mutating func requestClose() -> [Effect] {
        switch phase {
        case .idle:
            return [.emit(.closed)]
        case .opening:
            phase = .opening(closeWanted: true)
            return []
        case .open:
            phase = .closing
            return [.closePort]
        case .closing:
            return []
        case .stuck(let code):
            return [.emit(.closeFailed(code: code))]
        }
    }

    mutating func portOpened() -> [Effect] {
        guard case .opening(let closeWanted) = phase else { return [] }
        if closeWanted {
            phase = .closing
            return [.closePort]
        }
        phase = .open(removalReported: false)
        return [.emit(.opened)]
    }

    mutating func portClosed() -> [Effect] {
        switch phase {
        case .closing:
            phase = .idle
            return [.emit(.closed)]
        case .open(let removalReported):
            phase = .idle
            return removalReported ? [] : [.emit(.removed)]
        case .stuck:
            phase = .idle
            return [.emit(.closed)]
        case .idle, .opening:
            return []
        }
    }

    mutating func portCloseFailed(code: Int32) -> [Effect] {
        switch phase {
        case .closing, .open:
            phase = .stuck(code: code)
            return [.emit(.closeFailed(code: code))]
        case .idle, .opening, .stuck:
            return []
        }
    }

    mutating func portRemoved() -> [Effect] {
        guard case .open(let removalReported) = phase, !removalReported else { return [] }
        phase = .open(removalReported: true)
        return [.emit(.removed)]
    }

    mutating func portReceived(_ data: Data) -> [Effect] {
        guard case .open = phase else { return [] }
        return [.emit(.received(data))]
    }

    mutating func portError(code: Int32) -> [Effect] {
        switch phase {
        case .opening(let closeWanted):
            phase = .idle
            return [.emit(closeWanted ? .closed : .error(code: code))]
        case .open:
            return [.emit(.error(code: code))]
        case .closing:
            let deviceGoneOrNoise = [ENOTTY, ENXIO, EIO].contains(code)
            return deviceGoneOrNoise ? [] : portCloseFailed(code: code)
        case .idle, .stuck:
            return []
        }
    }
}

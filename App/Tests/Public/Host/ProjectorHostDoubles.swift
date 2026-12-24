import CoreGraphics
import Foundation

@testable import DerbyApp

final class FakeEnvironment: ProjectorDisplayEnvironment {
    var current: [ProjectorScreen]
    var mirroring = false
    init(_ screens: [ProjectorScreen]) { current = screens }
    func screens() -> [ProjectorScreen] { current }
    func isMirroring() -> Bool { mirroring }
}

@MainActor
final class FakeDriver: ProjectorWindowDriving {
    enum Call: Equatable {
        case show(String, CGRect)
        case hide
        case close
    }
    var calls: [Call] = []
    func show(on screen: ProjectorScreen, frame: CGRect) { calls.append(.show(screen.uuid, frame)) }
    func hide() { calls.append(.hide) }
    func close() { calls.append(.close) }
}

final class FakeSleep: SleepBlocker {
    var begun = 0
    var ended = 0
    func begin() { begun += 1 }
    func end() { ended += 1 }
}

final class MemoryProjectorStorage: ProjectorStorage {
    var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String?, forKey key: String) { values[key] = value }
}

@MainActor
final class FakeSettleScheduler: SettleScheduling {
    struct Pending {
        var delay: TimeInterval
        var action: @MainActor () -> Void
        var cancelled = false
    }
    private(set) var scheduled: [Pending] = []

    var live: [Pending] { scheduled.filter { !$0.cancelled } }

    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        scheduled.append(Pending(delay: delay, action: action))
        let index = scheduled.count - 1
        return { [weak self] in self?.scheduled[index].cancelled = true }
    }

    func fire() {
        let due = live
        for index in scheduled.indices { scheduled[index].cancelled = true }
        for pending in due { pending.action() }
    }
}

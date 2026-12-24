import CoreGraphics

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

import Foundation

@MainActor
protocol TimerTimeoutSetting: AnyObject {
    var resultTimeoutSeconds: Int { get }
    func setResultTimeoutSeconds(_ seconds: Int) throws
}

@MainActor
final class InMemoryTimerTimeout: TimerTimeoutSetting {
    struct Failure: Error {}

    private(set) var resultTimeoutSeconds: Int
    private(set) var writes = 0
    var failing = false

    init(seconds: Int = 30) {
        resultTimeoutSeconds = seconds
    }

    func setResultTimeoutSeconds(_ seconds: Int) throws {
        if failing { throw Failure() }
        writes += 1
        resultTimeoutSeconds = seconds
    }
}

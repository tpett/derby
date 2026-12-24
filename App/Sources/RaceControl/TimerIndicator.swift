import DerbyEngine

struct TimerIndicator: Equatable {
    var text: String
    var isProblem: Bool

    @MainActor
    static func make(_ connection: TimerConnection) -> TimerIndicator {
        switch connection {
        case .detached:
            TimerIndicator(text: "No timer connected.", isProblem: false)
        case .connected(let model):
            TimerIndicator(
                text: model.map { "Timer connected: \($0)." } ?? "Timer connected.",
                isProblem: false)
        case .disconnected(let reason):
            TimerIndicator(
                text: "Timer disconnected" + (reason.map { " (\($0))" } ?? "")
                    + ". Retrying every \(RaceEngine.reconnectDelaySeconds) seconds.",
                isProblem: true)
        }
    }
}

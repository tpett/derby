import DerbyCore

struct RaceControlBanner: Equatable {
    enum Kind: Equatable { case idle, stage, arm, waiting, running, review, noResult, warning }
    enum TimerLink: Equatable { case detached, connected, disconnected }

    struct Input: Equatable {
        var heat: HeatStatus?
        var heatName: String?
        var nextName: String?
        var isScheduleBuilt: Bool
        var hasPendingResult: Bool
        var isComplete: Bool
        var timer: TimerLink
        var noResultPrompt: Bool
    }

    var kind: Kind
    var title: String
    var detail: String?

    static func make(_ input: Input) -> RaceControlBanner {
        guard let status = input.heat else { return idle(input) }
        let name = input.heatName ?? "The heat"
        if input.hasPendingResult || input.isComplete {
            return RaceControlBanner(
                kind: .review, title: "Review the result, then accept",
                detail: "Edit any time if it looks wrong. Places update as you type.")
        }
        if input.noResultPrompt {
            return RaceControlBanner(
                kind: .noResult, title: "No result from the timer",
                detail: "Keep waiting, enter the times by hand, or re-run the heat.")
        }
        if input.timer == .disconnected, status == .armed || status == .running {
            return RaceControlBanner(
                kind: .warning, title: "The timer is disconnected",
                detail: "Retrying every 2 seconds. Type the times or re-run the heat.")
        }
        switch status {
        case .armed:
            return RaceControlBanner(
                kind: .waiting, title: "\(name) is armed", detail: "Waiting for the gate to open.")
        case .running:
            return RaceControlBanner(
                kind: .running, title: "\(name) is racing",
                detail: "Waiting for the timer's result, or type the times.")
        default:
            return RaceControlBanner(
                kind: .arm, title: "\(name) is staged",
                detail: input.timer == .detached
                    ? "No timer is connected. Type each lane's time, then accept."
                    : "Arm the gate when the cars are in place, or type the times.")
        }
    }

    private static func idle(_ input: Input) -> RaceControlBanner {
        if let next = input.nextName {
            return RaceControlBanner(
                kind: .stage, title: "Stage \(next)",
                detail: "Put the cars on the track, then stage the heat.")
        }
        if !input.isScheduleBuilt {
            return RaceControlBanner(
                kind: .idle, title: "Build the schedule to start racing",
                detail: "Heat Schedule builds the heats from the cars that are ready.")
        }
        return RaceControlBanner(
            kind: .idle, title: "No heat is waiting",
            detail: "Every heat has been raced. Add a one-off heat if you need another.")
    }
}

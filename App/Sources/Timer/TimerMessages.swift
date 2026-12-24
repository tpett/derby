import DerbyCore
import DerbyEngine
import DerbyTimer

enum TimerMessages {
    static func text(for warning: TimerWarning) -> String {
        switch warning {
        case .heat(let heat): text(for: heat)
        case .timeInEmptyLane(let lane, let timeUs):
            "The timer reported \(TimerTimeText.seconds(microseconds: timeUs)) for lane \(lane),"
                + " which has no car. It was not saved."
        case .unmappedSensor(let sensor): "The timer reported sensor \(sensor), which no lane uses."
        case .storeFailure: "The timer traffic could not be saved."
        case .unreadableLine(let detail):
            "The timer sent something the profile could not read. \(detail)"
        case .invalidTimerSettings:
            "The timer settings are not valid. The defaults apply until they are edited."
        }
    }

    static func text(for warning: HeatWarning) -> String {
        switch warning {
        case .unknownHeat: "That heat no longer exists."
        case .illegalTransition: "The heat cannot make that change from its current state."
        case .anotherHeatInProgress: "Another heat is already in progress."
        case .noPendingResult: "There is no result waiting."
        case .resultDiscardedBeforeArmed:
            "A result that arrived before the heat was armed was discarded."
        case .resultIgnoredNotArmed:
            "A timer result arrived while no heat was armed. It was not applied."
        case .gateIgnoredNotArmed: "The gate opened while no heat was armed. It was ignored."
        case .duplicateResultKeptFirst: "The timer sent a second result. The first one was kept."
        }
    }

    static func text(for error: SerialAdapterError) -> String {
        switch error {
        case .openFailed(let code), .closeFailed(let code): SerialFailure(code: code).message
        case .notConnected: "The timer is not connected."
        case .sendFailed: SerialFailure.deviceGone.message
        case .connectionInProgress: "The timer is still connecting or closing. Try again in a moment."
        }
    }

    static func text(for error: any Error) -> String {
        switch error {
        case let error as TimerSwitchError:
            switch error {
            case .blocked(let reason): reason
            case .busy: "A timer change is already in progress."
            case .noTimerChosen: "Choose a timer first."
            case .unavailable: "That timer is not available yet."
            case .noSimulator: "The simulator is not the active timer."
            case .noPort: "Choose a serial port first."
            case .noProfile:
                "This event has no timer profile. Open Timer Lab, pick a profile and press Use for this event."
            case .serial(let inner): text(for: inner)
            case .engine(let inner): SettingsMessages.message(for: inner, levelName: nil)
            }
        case let error as SimulatorError:
            switch error {
            case .notArmed: "Start a test run before simulating a run."
            case .notConnected: "The simulator is not connected."
            }
        case let error as EngineError: SettingsMessages.message(for: error, levelName: nil)
        default: "The timer could not be changed."
        }
    }
}

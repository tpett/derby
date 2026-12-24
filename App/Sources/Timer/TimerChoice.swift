import DerbyEngine

enum TimerChoice: Equatable, Sendable {
    case manual, simulator
}

enum TimerSwitchError: Error, Equatable {
    case blocked(String)
    case busy
    case noTimerChosen
    case unavailable
    case noSimulator
    case engine(EngineError)
}

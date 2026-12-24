import DerbyEngine
import DerbyTimer

enum TimerChoice: Equatable, Sendable {
    case manual, simulator, usb
}

enum TimerSwitchError: Error, Equatable {
    case blocked(String)
    case busy
    case noTimerChosen
    case unavailable
    case noSimulator
    case noPort
    case noProfile
    case serial(SerialAdapterError)
    case engine(EngineError)
}

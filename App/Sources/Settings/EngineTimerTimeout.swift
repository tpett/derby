import DerbyEngine

/// The Race Control timeout lives with the timer settings in the engine.
@MainActor
final class EngineTimerTimeout: TimerTimeoutSetting {
    private let engine: RaceEngine

    init(engine: RaceEngine) {
        self.engine = engine
    }

    var resultTimeoutSeconds: Int {
        (try? engine.timerSettings().resultTimeoutSeconds) ?? TimerSettings.defaultResultTimeoutSeconds
    }

    func setResultTimeoutSeconds(_ seconds: Int) throws {
        try engine.updateTimerSettings { $0.resultTimeoutSeconds = seconds }
    }
}

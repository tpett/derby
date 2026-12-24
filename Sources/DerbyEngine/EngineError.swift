import DerbyCore

/// Why a command was refused. A refused command writes nothing and leaves the snapshot as it was.
public enum EngineError: Error, Equatable, Sendable {
    case titleTooLong(length: Int)
    case troopLineTooLong(length: Int)
    case logoUnreadable
    case logoNotPNG
    case logoTooLarge(bytes: Int)
    case invalidSetting(SettingsField)
    case settingLockedAfterRacing(SettingsField)
    case openClassHasCars(count: Int)
    case levelHasCars(LevelID, count: Int)
    case levelNotFound(LevelID)
}

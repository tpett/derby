import DerbyCore

/// The newest heat event for the public display's scene sequencer. The serial changes on every
/// publication, so a repeated event is still seen.
public struct DisplayEventNotice: Sendable, Equatable {
    public let serial: Int
    public let event: DisplayEvent
}

extension DisplayGroup {
    /// A heat's group key names the group it raced in; anything unrecognised reads as all levels.
    public init(heatGroupKey key: String) {
        switch key {
        case "open": self = .open
        case "champion": self = .champion
        case _ where key.hasPrefix("level-"):
            self = Int64(key.dropFirst("level-".count)).map { .level(LevelID($0)) } ?? .allLevels
        default: self = .allLevels
        }
    }
}

/// What a standings view covers.
public enum DisplayGroup: Hashable, Sendable {
    case allLevels
    case level(LevelID)
    case open
    case champion
}

/// What a podium covers. No award comes from the all-levels view, so it has no podium.
public enum PodiumGroup: Hashable, Sendable {
    case level(LevelID)
    case open
    case champion
}

public enum DisplayScene: Hashable, Sendable {
    case welcome
    case nowRacing
    case heatResult
    case upNext
    case standings(DisplayGroup)
    case podium(PodiumGroup)
    case designAwards(level: AwardScope<LevelID>, bodyType: AwardScope<BodyType>)
}

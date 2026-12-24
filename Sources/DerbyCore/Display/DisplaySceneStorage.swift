extension DisplayScene {
    public struct Storage: Hashable, Sendable {
        public var name: String
        public var parameters: String?
    }

    /// The `display_state` scene and scene_parameters columns.
    public var storage: Storage {
        switch self {
        case .welcome: Storage(name: "welcome")
        case .nowRacing: Storage(name: "now_racing")
        case .heatResult: Storage(name: "heat_result")
        case .upNext: Storage(name: "up_next")
        case .standings(let group): Storage(name: "standings", parameters: group.stored)
        case .podium(let group): Storage(name: "podium", parameters: group.stored)
        case .designAwards(let level, let bodyType):
            Storage(
                name: "design_awards",
                parameters: "level:\(level.stored { String($0.rawValue) }),"
                    + "body:\(bodyType.stored(\.rawValue))")
        }
    }

    /// Nil when the stored form is not one `storage` produces.
    public init?(storedName name: String, parameters: String?) {
        switch (name, parameters) {
        case ("welcome", nil): self = .welcome
        case ("now_racing", nil): self = .nowRacing
        case ("heat_result", nil): self = .heatResult
        case ("up_next", nil): self = .upNext
        case ("standings", let text?):
            guard let group = DisplayGroup(stored: text) else { return nil }
            self = .standings(group)
        case ("podium", let text?):
            guard let group = PodiumGroup(stored: text) else { return nil }
            self = .podium(group)
        case ("design_awards", let text?):
            let parts = text.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2,
                let level = AwardScope<LevelID>(
                    stored: parts[0], prefix: "level:", { Int64($0).map(LevelID.init) }),
                let body = AwardScope<BodyType>(
                    stored: parts[1], prefix: "body:", { BodyType(rawValue: String($0)) })
            else { return nil }
            self = .designAwards(level: level, bodyType: body)
        default: return nil
        }
    }
}

extension AwardScope {
    fileprivate func stored(_ value: (Value) -> String) -> String {
        switch self {
        case .all: "all"
        case .only(let v): value(v)
        }
    }

    fileprivate init?(
        stored text: Substring, prefix: String, _ parse: (Substring) -> Value?
    ) {
        guard text.hasPrefix(prefix) else { return nil }
        let rest = text.dropFirst(prefix.count)
        if rest == "all" {
            self = .all
        } else if let value = parse(rest) {
            self = .only(value)
        } else {
            return nil
        }
    }
}

extension DisplayGroup {
    fileprivate var stored: String {
        switch self {
        case .allLevels: "all"
        case .level(let id): "level:\(id.rawValue)"
        case .open: "open"
        case .champion: "champion"
        }
    }

    fileprivate init?(stored text: String) {
        switch text {
        case "all": self = .allLevels
        case "open": self = .open
        case "champion": self = .champion
        default:
            guard let id = Self.levelID(in: text) else { return nil }
            self = .level(id)
        }
    }

    fileprivate static func levelID(in text: String) -> LevelID? {
        guard text.hasPrefix("level:"), let raw = Int64(text.dropFirst("level:".count)) else {
            return nil
        }
        return LevelID(raw)
    }
}

extension PodiumGroup {
    fileprivate var stored: String {
        switch self {
        case .level(let id): "level:\(id.rawValue)"
        case .open: "open"
        case .champion: "champion"
        }
    }

    fileprivate init?(stored text: String) {
        guard let group = DisplayGroup(stored: text) else { return nil }
        switch group {
        case .allLevels: return nil
        case .level(let id): self = .level(id)
        case .open: self = .open
        case .champion: self = .champion
        }
    }
}

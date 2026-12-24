public struct Level: Hashable, Sendable {
    public var id: LevelID?
    public var name: String
    public var sortOrder: Int
    public var enabled: Bool

    public init(id: LevelID? = nil, name: String, sortOrder: Int, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.enabled = enabled
    }

    public static let defaults: [Level] = [
        "Foxes", "Hawks", "Mountain Lions", "Navigators", "Adventurers",
    ].enumerated().map { Level(name: $1, sortOrder: $0) }
}

import DerbyCore

/// Moves between award groups that have something to show; empty groups are skipped.
struct DesignAwardsPager: Equatable {
    enum Move: Equatable {
        case next, previous
    }

    enum Key: Equatable {
        case space, leftArrow, rightArrow, upArrow, downArrow
    }

    typealias Start = (level: AwardScope<LevelID>, bodyType: AwardScope<BodyType>)

    private(set) var groups: [DesignAwardGroup]
    private var index: Int?

    init(groups: [DesignAwardGroup], start: Start? = nil) {
        self.groups = groups
        index = Self.resolve(groups, preferring: start)
    }

    var current: DesignAwardGroup? { index.map { groups[$0] } }

    static func move(for key: Key) -> Move {
        switch key {
        case .space, .rightArrow, .downArrow: .next
        case .leftArrow, .upArrow: .previous
        }
    }

    @discardableResult
    mutating func move(_ move: Move) -> Bool {
        guard let index else { return false }
        let candidates =
            switch move {
            case .next: Array(groups.indices.dropFirst(index + 1))
            case .previous: Array(groups.indices.prefix(index).reversed())
            }
        guard let target = candidates.first(where: { !groups[$0].isEmpty }) else { return false }
        self.index = target
        return true
    }

    @discardableResult
    mutating func handle(_ key: Key) -> Bool {
        move(Self.move(for: key))
    }

    /// Stays on the same group when it still has awards.
    mutating func update(groups next: [DesignAwardGroup]) {
        let staying = current.map { (level: $0.level, bodyType: $0.bodyType) }
        groups = next
        index = Self.resolve(next, preferring: staying)
    }

    private static func resolve(_ groups: [DesignAwardGroup], preferring start: Start?) -> Int? {
        if let start,
            let match = groups.firstIndex(where: {
                $0.level == start.level && $0.bodyType == start.bodyType && !$0.isEmpty
            })
        {
            return match
        }
        return groups.firstIndex { !$0.isEmpty }
    }
}

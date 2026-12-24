import DerbyCore

struct SceneHeat: Equatable {
    var id: Int
    var stage: HeatStage
    var kind: HeatKind
    var sequence: Int
    var status: HeatStatus
    /// `lanes[0]` is lane 1; nil is a lane nobody was placed in.
    var lanes: [EntryID?]
}

extension SceneHeat {
    static func queuedInOrder(_ heats: [SceneHeat]) -> [SceneHeat] {
        heats.filter { $0.status == .queued }.sorted { $0.sequence < $1.sequence }
    }
}

extension Entry {
    var isActiveInLineup: Bool { !isWithdrawn && !isRemoved }
}

enum SceneLane {
    static func color(forLane lane: Int) -> ThemeToken {
        let colors: [ThemeToken] = [.orange, .sky, .tan, .green]
        return colors[((lane - 1) % colors.count + colors.count) % colors.count]
    }
}

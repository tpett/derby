import DerbyCore

struct PodiumHeading: Equatable {
    var qualifier: String
    var text: String

    static func resolve(group: DisplayGroup, levelNames: [LevelID: String]) -> PodiumHeading {
        switch group {
        case .champion:
            PodiumHeading(qualifier: ChampionLabels.race, text: ChampionLabels.champions)
        case .level(let id):
            heading(levelNames[id] ?? "Level")
        case .open:
            heading("Open class")
        case .allLevels:
            heading("All levels")
        }
    }

    private static func heading(_ qualifier: String) -> PodiumHeading {
        PodiumHeading(qualifier: qualifier, text: ChampionLabels.champions(of: qualifier))
    }
}

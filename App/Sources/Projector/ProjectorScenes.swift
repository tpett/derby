import DerbyCore
import SwiftUI

enum ProjectorShortcuts {
    static let openCloseKey: KeyEquivalent = "p"
    static let openCloseModifiers: EventModifiers = [.option, .command]
}

enum ProjectorSceneKind: CaseIterable, Identifiable {
    case nowRacing, heatResult, upNext, standings, welcome, podium, designAwards

    static let shortcutModifiers: EventModifiers = .command

    var id: Self { self }

    init(_ scene: DisplayScene) {
        switch scene {
        case .nowRacing: self = .nowRacing
        case .heatResult: self = .heatResult
        case .upNext: self = .upNext
        case .standings: self = .standings
        case .welcome: self = .welcome
        case .podium: self = .podium
        case .designAwards: self = .designAwards
        }
    }

    var title: String {
        switch self {
        case .nowRacing: "Now Racing"
        case .heatResult: "Heat Result"
        case .upNext: "Up Next"
        case .standings: "Standings"
        case .welcome: "Welcome"
        case .podium: "Podium"
        case .designAwards: "Design Awards"
        }
    }

    var shortcutDigit: Character {
        Character(String((Self.allCases.firstIndex(of: self) ?? 0) + 1))
    }

    var shortcutKey: KeyEquivalent { KeyEquivalent(shortcutDigit) }

    var hasGroups: Bool {
        switch self {
        case .standings, .podium, .designAwards: true
        default: false
        }
    }
}

struct ProjectorSceneChoice: Identifiable, Equatable {
    var title: String
    var scene: DisplayScene
    var isCurrent: Bool

    var id: DisplayScene { scene }
}

struct ProjectorSceneButton: Identifiable {
    var kind: ProjectorSceneKind
    var isCurrent: Bool
    var choices: [ProjectorSceneChoice]
    /// What the button and its shortcut show: the open group when the scene is already up, else the first.
    var target: DisplayScene?
    var blocker: String?

    var id: ProjectorSceneKind { kind }
    var title: String { kind.title }
}

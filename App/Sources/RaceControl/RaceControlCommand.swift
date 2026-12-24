import SwiftUI

enum RaceControlCommand: CaseIterable {
    case stageNext, rerun

    var key: KeyEquivalent {
        switch self {
        case .stageNext: "n"
        case .rerun: "r"
        }
    }

    var modifiers: EventModifiers { .command }

    var chordHint: String { ShortcutChord(key: key.character, modifiers: modifiers).hint }

    @MainActor
    func title(_ model: RaceControlModel) -> String {
        switch self {
        case .stageNext: model.stageLabel
        case .rerun: "Re-run heat"
        }
    }

    @MainActor
    func blocker(_ model: RaceControlModel) -> String? {
        switch self {
        case .stageNext: model.stageBlocker
        case .rerun: model.rerunBlocker
        }
    }

    @MainActor
    func perform(_ model: RaceControlModel) async {
        switch self {
        case .stageNext: await model.stageNext()
        case .rerun: model.rerunCurrent()
        }
    }
}

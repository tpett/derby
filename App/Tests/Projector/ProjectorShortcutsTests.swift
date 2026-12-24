import SwiftUI
import XCTest

@testable import DerbyApp

final class ProjectorShortcutsTests: XCTestCase {
    private struct Chord: Hashable {
        var key: Character
        var modifiers: Int
    }

    private func chord(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> Chord {
        Chord(key: key.character, modifiers: modifiers.rawValue)
    }

    func testScenesTakeCommandOneThroughSevenInPanelOrder() {
        XCTAssertEqual(
            ProjectorSceneKind.allCases.map { chord($0.shortcutKey, ProjectorSceneKind.shortcutModifiers) },
            (1...7).map { chord(KeyEquivalent(Character(String($0))), .command) })
    }

    @MainActor
    func testNoShortcutIsUsedTwice() {
        var chords = ProjectorSceneKind.allCases.map { chord($0.shortcutKey, ProjectorSceneKind.shortcutModifiers) }
        chords += RaceControlCommand.allCases.map { chord($0.key, $0.modifiers) }
        chords += SidebarScreen.allCases.map { chord($0.shortcutKey, [.option, .command]) }
        chords += [
            chord(AppShortcuts.newEventKey, AppShortcuts.newEventModifiers),
            chord(AppShortcuts.backUpNowKey, AppShortcuts.backUpNowModifiers),
        ]
        chords.append(chord(ProjectorShortcuts.openCloseKey, ProjectorShortcuts.openCloseModifiers))
        XCTAssertEqual(chords.count, Set(chords).count)
    }
}

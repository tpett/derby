import SwiftUI
import XCTest

@testable import DerbyApp

final class ShortcutRegistryTests: XCTestCase {
    private func names(_ bindings: [ShortcutBinding]) -> Set<String> { Set(bindings.map(\.name)) }

    func testNoTwoBindingsOnOneChordCanBeVisibleTogether() {
        let byChord = Dictionary(grouping: ShortcutRegistry.all, by: \.chord)
        for (chord, bindings) in byChord where bindings.count > 1 {
            for (index, first) in bindings.enumerated() {
                for second in bindings[(index + 1)...] {
                    XCTAssertFalse(
                        first.scope.canShowWith(second.scope),
                        "\(chord.hint): \(first.name) and \(second.name) can both be on screen")
                }
            }
        }
    }

    func testTheOnlyRepeatedChordsAreTheTwoKnownPairsOnDifferentScreens() {
        let repeated = Dictionary(grouping: ShortcutRegistry.all, by: \.chord).filter { $0.value.count > 1 }
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: repeated.map { ($0.key.hint, names($0.value)) }),
            [
                "⌘R": ["auditReload", "rerun"],
                "⌘S": ["rosterSave", "timerLabSave"],
            ])
        XCTAssertEqual(AppShortcut.auditReload.scope, .screen(.settings))
        XCTAssertEqual(AppShortcut.rosterSave.scope, .screen(.roster))
        XCTAssertEqual(AppShortcut.timerLabSave.scope, .screen(.timerDisplay))
        XCTAssertEqual(ShortcutRegistry.all.first { $0.name == "rerun" }?.scope, .screen(.raceControl))
    }

    func testShiftCommandLIsOnlyTheTimerLab() {
        let owners = ShortcutRegistry.all.filter { $0.chord.hint == "⇧⌘L" }
        XCTAssertEqual(owners.map(\.name), ["timerLab"])
        XCTAssertEqual(AppShortcut.timerLab.scope, .global)
    }

    func testTheRegistryCoversEveryFamilyOfShortcut() {
        let all = names(ShortcutRegistry.all)
        XCTAssertTrue(all.isSuperset(of: Set(AppShortcut.allCases.map(\.name))))
        XCTAssertEqual(ShortcutRegistry.all.filter { $0.name.hasPrefix("go.") }.count, SidebarScreen.allCases.count)
        XCTAssertEqual(
            ShortcutRegistry.all.filter { $0.name.hasPrefix("scene.") }.count, ProjectorSceneKind.allCases.count)
        XCTAssertTrue(all.isSuperset(of: ["stageNext", "rerun"]))
    }

    func testAChordSpellsItsModifiersInMenuOrder() {
        XCTAssertEqual(AppShortcut.newEvent.chord.hint, "⌥⌘N")
        XCTAssertEqual(AppShortcut.backUpNow.chord.hint, "⇧⌘U")
        XCTAssertEqual(AppShortcut.help.chord.hint, "⌘?")
    }
}

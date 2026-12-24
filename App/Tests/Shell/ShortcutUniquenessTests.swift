import SwiftUI
import XCTest

@testable import DerbyApp

final class ShortcutUniquenessTests: XCTestCase {
    private struct Binding: Hashable {
        let key: String
        let modifiers: [String]
    }

    // Keyed by shortcut; the surface list names screens that can never be visible together.
    private static let scopedDuplicates: [String: Int] = [
        "⌘R": 2,  // Audit sheet Reload, Race Control Re-run
        "⌘S": 2,  // Timer Lab sheet Save, Roster form Save
    ]

    private func modifierNames(_ modifiers: EventModifiers) -> [String] {
        var names: [String] = []
        if modifiers.contains(.control) { names.append("⌃") }
        if modifiers.contains(.option) { names.append("⌥") }
        if modifiers.contains(.shift) { names.append("⇧") }
        if modifiers.contains(.command) { names.append("⌘") }
        return names
    }

    private func label(_ binding: Binding) -> String {
        binding.modifiers.joined() + binding.key.uppercased()
    }

    private func sourceBindings() throws -> [Binding] {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources")
        let pattern = try NSRegularExpression(
            pattern: #"\.keyboardShortcut\(\s*"(.)"\s*(?:,\s*modifiers:\s*(\[[^\]]*\]|\.\w+))?\s*\)"#)
        var found: [Binding] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let key = String(text[Range(match.range(at: 1), in: text)!])
                var names: [String] = []
                if let range = Range(match.range(at: 2), in: text) {
                    let spec = text[range]
                    if spec.contains("control") { names.append("⌃") }
                    if spec.contains("option") { names.append("⌥") }
                    if spec.contains("shift") { names.append("⇧") }
                    if spec.contains("command") { names.append("⌘") }
                } else {
                    names = ["⌘"]
                }
                found.append(Binding(key: key, modifiers: names))
            }
        }
        return found
    }

    private func modelBindings() -> [Binding] {
        func make(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> Binding {
            Binding(key: String(key.character), modifiers: modifierNames(modifiers))
        }
        var found = [
            make(AppShortcuts.newEventKey, AppShortcuts.newEventModifiers),
            make(AppShortcuts.backUpNowKey, AppShortcuts.backUpNowModifiers),
            make(ProjectorShortcuts.openCloseKey, ProjectorShortcuts.openCloseModifiers),
        ]
        found += SidebarScreen.allCases.map { make($0.shortcutKey, [.option, .command]) }
        found += ProjectorSceneKind.allCases.map { make($0.shortcutKey, ProjectorSceneKind.shortcutModifiers) }
        found += RaceControlCommand.allCases.map { make($0.key, $0.modifiers) }
        return found
    }

    func testNoShortcutIsBoundTwiceExceptKnownNeverCoVisibleOnes() throws {
        let all = try sourceBindings() + modelBindings()
        XCTAssertGreaterThan(all.count, 20)
        let counts = Dictionary(grouping: all, by: label).mapValues(\.count).filter { $0.value > 1 }
        XCTAssertEqual(counts, Self.scopedDuplicates)
    }

    func testShiftCommandLBelongsOnlyToTimerLab() throws {
        let all = try sourceBindings() + modelBindings()
        XCTAssertEqual(all.filter { label($0) == "⇧⌘L" }.count, 1)
    }
}

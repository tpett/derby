import XCTest

@testable import DerbyApp

final class HelpContentTests: XCTestCase {
    private var text: String { HelpContent.topics.flatMap(\.steps).joined(separator: "\n") }

    private func topic(_ title: String) -> String {
        HelpContent.topics.first { $0.title == title }?.steps.joined(separator: "\n") ?? ""
    }

    func testEveryShortcutHelpQuotesIsRegistered() throws {
        let registered = Set(ShortcutRegistry.all.map(\.chord.hint))
        let quoted = try NSRegularExpression(pattern: "[⌃⌥⇧⌘]+[A-Z0-9,?]")
        let found = quoted.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { String(text[Range($0.range, in: text)!]) }
        XCTAssertFalse(found.isEmpty)
        for hint in found { XCTAssertTrue(registered.contains(hint), hint) }
    }

    func testEveryMenuPathHelpNamesIsARealMenuItem() throws {
        let path = try NSRegularExpression(pattern: "(File|Projector|Go|Derby|Help) > ")
        for match in path.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let rest = String(text[Range(match.range, in: text)!.lowerBound...])
            XCTAssertTrue(
                MenuPaths.all.contains { rest.hasPrefix($0) }, "no menu item starts: \(rest.prefix(40))")
        }
    }

    func testQuitMidHeatSeparatesSavedResultsFromLostDrafts() {
        let recovery = topic("If the app quits mid-heat")
        XCTAssertTrue(recovery.contains("Accept result"))
        XCTAssertTrue(recovery.contains("Re-run heat"))
        XCTAssertTrue(recovery.contains("Arm gate"))
        XCTAssertTrue(recovery.contains("Jumped rail"))
        XCTAssertTrue(recovery.contains("type them again"))
        XCTAssertFalse(recovery.contains("Arm it again."))
    }

    func testNoTimerPathIsDescribedEndToEnd() {
        let manual = topic("Racing without the timer")
        for phrase in ["Manual entry", "Arm gate", "Enter by hand", "Accept result", "Keep waiting"] {
            XCTAssertTrue(manual.contains(phrase), phrase)
        }
    }

    func testSecondMacRecoveryReselectsAndChecksTheBackupDestination() {
        let laptop = topic("If the laptop fails")
        for phrase in ["snapshots/", "assets/", "Backups", "Back Up Now", "old Mac"] {
            XCTAssertTrue(laptop.contains(phrase), phrase)
        }
        XCTAssertTrue(laptop.contains(MenuPaths.restoreBackup))
    }

    func testEveryTopicHasSteps() {
        XCTAssertEqual(
            HelpContent.topics.map(\.title),
            [
                "Race day, step by step", "Racing without the timer", "Fixing a mistake",
                "If the app quits mid-heat", "If the laptop fails",
            ])
        for topic in HelpContent.topics { XCTAssertFalse(topic.steps.isEmpty, topic.title) }
    }
}

import XCTest

@testable import DerbyApp

@MainActor
final class ShellCommandsTests: XCTestCase {
    func testSettingsWithAnEventOpensEventSettings() {
        let navigation = AppNavigation()
        navigation.selection = .roster
        navigation.openSettings(hasEvent: true)
        XCTAssertEqual(navigation.selection, .settings)
        XCTAssertNil(navigation.settingsNotice)
    }

    func testSettingsWithoutAnEventExplainsInsteadOfNavigating() {
        let navigation = AppNavigation()
        navigation.selection = .roster
        navigation.openSettings(hasEvent: false)
        XCTAssertEqual(navigation.selection, .roster)
        XCTAssertEqual(
            navigation.settingsNotice,
            "Event Settings belong to an event. Create or open an event first.")
    }

    func testWelcomeTooltipsNameTheShortcutsTheMenusActuallyUse() {
        XCTAssertEqual(WelcomeView.newEventHelp, "Create a new event (⌥⌘N)")
        XCTAssertEqual(AppShortcuts.newEventHint, "⌥⌘N")
    }

    func testHelpCoversRaceDayAndRecoveryOffline() {
        let titles = HelpContent.topics.map(\.title)
        XCTAssertEqual(
            titles,
            [
                "Race day, step by step", "Fixing a mistake", "If the app quits mid-heat",
                "If the laptop fails",
            ])
        for topic in HelpContent.topics {
            XCTAssertFalse(topic.steps.isEmpty, topic.title)
            XCTAssertTrue(topic.steps.allSatisfy { !$0.isEmpty }, topic.title)
        }
    }

    func testRecoveryHelpNamesTheMenuCommandsThatExist() {
        let recovery = HelpContent.topics.flatMap(\.steps).joined(separator: "\n")
        XCTAssertTrue(recovery.contains("File > Restore From Backup…"))
        XCTAssertTrue(recovery.contains("File > Open Recent"))
        XCTAssertTrue(recovery.contains("Staged"))
    }

    func testAnUnavailablePrintCommandKeepsItsTitleAndExplainsInHelp() {
        let command = PrintCommand.unavailable("Open an event.")
        XCTAssertEqual(PrintCommand.menuTitle(for: command), "Print…")
        XCTAssertEqual(PrintCommand.helpText(for: command), "Open an event.")
        XCTAssertNil(PrintCommand.helpText(for: .ballots))
    }
}

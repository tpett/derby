import XCTest

@testable import DerbyApp

@MainActor
final class ShellCommandsTests: XCTestCase {
    private final class Windows {
        var opened: [String] = []
    }

    private func actions(
        _ navigation: AppNavigation, hasEvent: Bool, windows: Windows = Windows()
    ) -> (ShellActions, Windows) {
        (
            ShellActions(
                navigation: navigation, hasEvent: { hasEvent }, openWindow: { windows.opened.append($0) }),
            windows
        )
    }

    func testSettingsWithAnEventOpensEventSettingsFromAnyScreen() {
        for screen in SidebarScreen.allCases {
            let navigation = AppNavigation()
            navigation.selection = screen
            let (shell, windows) = actions(navigation, hasEvent: true)
            shell.openSettings()
            XCTAssertEqual(navigation.selection, .settings)
            XCTAssertNil(navigation.settingsNotice)
            XCTAssertEqual(windows.opened, [])
        }
    }

    func testSettingsWithoutAnEventExplainsInsteadOfNavigating() {
        let navigation = AppNavigation()
        navigation.selection = .roster
        let (shell, _) = actions(navigation, hasEvent: false)
        shell.openSettings()
        XCTAssertEqual(navigation.selection, .roster)
        XCTAssertNotNil(navigation.settingsNotice)
    }

    func testHelpOpensTheHelpWindowWithOrWithoutAnEvent() {
        for hasEvent in [true, false] {
            let navigation = AppNavigation()
            let (shell, windows) = actions(navigation, hasEvent: hasEvent)
            shell.openHelp()
            XCTAssertEqual(windows.opened, [HelpView.windowID])
            XCTAssertEqual(navigation.selection, .raceControl)
        }
    }

    func testTimerLabOpensFromSettingsAndFromTheTimerScreen() {
        for start in [SidebarScreen.settings, .timerDisplay, .raceControl] {
            let navigation = AppNavigation()
            navigation.selection = start
            let (shell, _) = actions(navigation, hasEvent: true)
            shell.openTimerLab()
            XCTAssertEqual(navigation.selection, .timerDisplay, "\(start)")
            XCTAssertTrue(navigation.consumeTimerLabRequest(), "\(start)")
            XCTAssertFalse(navigation.consumeTimerLabRequest(), "a request is served once")
        }
    }

    func testTimerLabNeedsAnEvent() {
        let navigation = AppNavigation()
        navigation.selection = .roster
        let (shell, _) = actions(navigation, hasEvent: false)
        XCTAssertFalse(shell.canOpenTimerLab)
        shell.openTimerLab()
        XCTAssertEqual(navigation.selection, .roster)
        XCTAssertFalse(navigation.consumeTimerLabRequest())
    }

    func testTheShellCommandsUseTheirRegisteredShortcuts() {
        XCTAssertEqual(AppShortcut.settings.chord.hint, "⌘,")
        XCTAssertEqual(AppShortcut.help.chord.hint, "⌘?")
        XCTAssertEqual(AppShortcut.timerLab.chord.hint, "⇧⌘L")
    }

    func testWelcomeNamesTheRegisteredNewEventShortcut() {
        XCTAssertTrue(WelcomeView.newEventHelp.contains(AppShortcut.newEvent.chord.hint))
    }

    func testAnUnavailablePrintCommandKeepsItsTitleAndExplainsInHelp() {
        let command = PrintCommand.unavailable("Open an event.")
        XCTAssertEqual(PrintCommand.menuTitle(for: command), "Print…")
        XCTAssertEqual(PrintCommand.helpText(for: command), "Open an event.")
        XCTAssertNil(PrintCommand.helpText(for: .ballots))
    }
}

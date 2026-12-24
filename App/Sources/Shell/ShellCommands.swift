import SwiftUI

@MainActor
struct ShellActions {
    let navigation: AppNavigation
    let hasEvent: () -> Bool
    let openWindow: (String) -> Void

    var canOpenTimerLab: Bool { hasEvent() }

    func openSettings() { navigation.openSettings(hasEvent: hasEvent()) }

    func openHelp() { openWindow(HelpView.windowID) }

    func openTimerLab() {
        guard canOpenTimerLab else { return }
        navigation.requestTimerLab()
    }
}

struct ShellCommands: Commands {
    let navigation: AppNavigation
    let session: EventSession
    @Environment(\.openWindow) private var openWindow

    private var actions: ShellActions {
        ShellActions(
            navigation: navigation, hasEvent: { session.engine != nil },
            openWindow: { openWindow(id: $0) })
    }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button(AppShortcut.settings.menuTitle ?? "") { actions.openSettings() }
                .keyboardShortcut(AppShortcut.settings)
        }
        CommandGroup(replacing: .help) {
            Button(AppShortcut.help.menuTitle ?? "") { actions.openHelp() }
                .keyboardShortcut(AppShortcut.help)
        }
        CommandMenu("Go") {
            ForEach(SidebarScreen.allCases) { screen in
                Button(screen.title) { navigation.selection = screen }
                    .keyboardShortcut(screen.shortcutKey, modifiers: [.option, .command])
            }
            Divider()
            Button(AppShortcut.timerLab.menuTitle ?? "") { actions.openTimerLab() }
                .keyboardShortcut(AppShortcut.timerLab)
                .disabled(!actions.canOpenTimerLab)
        }
    }
}

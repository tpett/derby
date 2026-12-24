import SwiftUI

struct ShellCommands: Commands {
    let navigation: AppNavigation
    let session: EventSession
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { navigation.openSettings(hasEvent: session.engine != nil) }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .help) {
            Button("Derby Help") { openWindow(id: HelpView.windowID) }
                .keyboardShortcut("?")
        }
    }
}

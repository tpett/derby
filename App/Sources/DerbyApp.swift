import SwiftUI

@main
struct DerbyApp: App {
    @State private var navigation = AppNavigation()

    var body: some Scene {
        WindowGroup("Worthy Derby", id: "management") {
            ManagementView(navigation: navigation)
        }
        .defaultSize(width: 1440, height: 900)
        .handlesExternalEvents(matching: ["management"])
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Go") {
                ForEach(SidebarScreen.allCases) { screen in
                    Button(screen.title) { navigation.selection = screen }
                        .keyboardShortcut(screen.shortcutKey, modifiers: [.option, .command])
                }
            }
        }

        Window("Public Screen", id: "public") {
            PublicWindowPlaceholder()
        }
    }
}

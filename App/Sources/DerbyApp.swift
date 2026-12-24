import SwiftUI

@main
struct DerbyApp: App {
    @State private var navigation = AppNavigation()
    @State private var session = EventSession.live

    var body: some Scene {
        WindowGroup("Worthy Derby", id: "management") {
            ManagementView(navigation: navigation, session: session)
        }
        .defaultSize(width: 1440, height: 900)
        .handlesExternalEvents(matching: ["management"])
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Event…") { session.isCreatingEvent = true }
                    .keyboardShortcut("n")
                Button("Open Event…") { session.chooseAndOpenEvent() }
                    .keyboardShortcut("o")
                Menu("Open Recent") {
                    ForEach(session.recents.urls, id: \.path) { url in
                        Button(url.deletingPathExtension().lastPathComponent) {
                            session.requestOpen(url)
                        }
                    }
                }
                .disabled(session.recents.urls.isEmpty)
            }
            CommandGroup(replacing: .printItem) {
                let command = PrintCommand.resolve(
                    screen: navigation.selection, hasEvent: session.engine != nil)
                Button(PrintCommand.menuTitle(for: command)) {
                    if let engine = session.engine {
                        CheckInSheetPrinter.printSheet(CheckInSheetPaginator.pages(engine: engine))
                    }
                }
                .keyboardShortcut("p")
                .disabled(command != .checkInSheet)
            }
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

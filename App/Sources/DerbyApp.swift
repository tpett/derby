import SwiftUI

@main
struct DerbyApp: App {
    @State private var navigation = AppNavigation()
    @State private var session = EventSession.live
    @State private var projector = ProjectorHost.live(session: EventSession.live)

    var body: some Scene {
        WindowGroup("Worthy Derby", id: "management") {
            ManagementView(navigation: navigation, session: session, projector: projector)
                .handlesExternalEvents(preferring: ["management"], allowing: ["*"])
        }
        .defaultSize(width: 1440, height: 900)
        .handlesExternalEvents(matching: ["management"])
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Event…") { session.isCreatingEvent = true }
                    .keyboardShortcut(AppShortcuts.newEventKey, modifiers: AppShortcuts.newEventModifiers)
                Button("Open Event…") { session.chooseAndOpenEvent() }
                    .keyboardShortcut("o")
                Button("Restore From Backup…") { session.isRestoringBackup = true }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Menu("Open Recent") {
                    ForEach(session.recents.urls, id: \.path) { url in
                        Button(url.deletingPathExtension().lastPathComponent) {
                            session.requestOpen(url)
                        }
                    }
                    Divider()
                    Button("Clear Menu") { session.clearRecentEvents() }
                }
                .disabled(session.recents.urls.isEmpty)
            }
            CommandGroup(after: .newItem) {
                Button("Back Up Now") { session.backUpNow() }
                    .keyboardShortcut(AppShortcuts.backUpNowKey, modifiers: AppShortcuts.backUpNowModifiers)
                    .disabled(session.backUpNowBlocker != nil)
            }
            CommandGroup(replacing: .printItem) {
                let snapshot = session.engine?.snapshot
                let command = PrintCommand.resolve(
                    screen: navigation.selection, hasEvent: session.engine != nil,
                    ballotBlocker: snapshot.flatMap {
                        BallotPaginator.blocker(
                            judges: $0.judging.judges, report: $0.judging.report)
                    })
                Button(PrintCommand.menuTitle(for: command)) {
                    guard let engine = session.engine else { return }
                    switch command {
                    case .checkInSheet:
                        CheckInSheetPrinter.printSheet(CheckInSheetPaginator.pages(engine: engine))
                    case .ballots:
                        BallotPDF.printBallots(BallotPaginator.pages(engine: engine))
                    case .unavailable: break
                    }
                }
                .keyboardShortcut("p")
                .help(PrintCommand.helpText(for: command) ?? "")
                .disabled({ if case .unavailable = command { true } else { false } }())
            }
            ShellCommands(navigation: navigation, session: session)
            ProjectorCommands(host: projector, session: session)
            CommandMenu("Go") {
                ForEach(SidebarScreen.allCases) { screen in
                    Button(screen.title) { navigation.selection = screen }
                        .keyboardShortcut(screen.shortcutKey, modifiers: [.option, .command])
                }
            }
        }
        Window("Derby Help", id: HelpView.windowID) { HelpView() }
    }
}

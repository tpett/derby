import SwiftUI

/// The test host is launched with `-derbyBackgroundHost YES` so it exposes no window of its own; hosted tests
/// bring their own off-screen windows.
@main
enum DerbyLaunch {
    static func main() {
        if UserDefaults.standard.bool(forKey: "derbyBackgroundHost") {
            BackgroundHostApp.main()
        } else {
            DerbyApp.main()
        }
    }
}

struct BackgroundHostApp: App {
    var body: some Scene {
        Settings { EmptyView() }
    }
}

struct DerbyApp: App {
    @State private var navigation = AppNavigation()
    @State private var session = EventSession.live
    @State private var projector = ProjectorHost.live(session: EventSession.live)

    init() {
        AppAppearance.pin()
    }

    var body: some Scene {
        WindowGroup("Worthy Derby", id: "management") {
            ManagementView(navigation: navigation, session: session, projector: projector)
                .handlesExternalEvents(preferring: ["management"], allowing: ["*"])
                .appDefaultFont()
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1440, height: 900)
        .handlesExternalEvents(matching: ["management"])
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(AppShortcut.newEvent.menuTitle ?? "") { session.beginCreate() }
                    .keyboardShortcut(AppShortcut.newEvent)
                Button(AppShortcut.openEvent.menuTitle ?? "") { session.chooseAndOpenEvent() }
                    .keyboardShortcut(AppShortcut.openEvent)
                Button(AppShortcut.restoreBackup.menuTitle ?? "") { session.beginRestore() }
                    .keyboardShortcut(AppShortcut.restoreBackup)
                Menu(MenuPaths.openRecentTitle) {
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
                Button(AppShortcut.backUpNow.menuTitle ?? "") { session.backUpNow() }
                    .keyboardShortcut(AppShortcut.backUpNow)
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
                .keyboardShortcut(AppShortcut.print)
                .help(PrintCommand.helpText(for: command) ?? "")
                .disabled({ if case .unavailable = command { true } else { false } }())
            }
            ShellCommands(navigation: navigation, session: session)
            ProjectorCommands(host: projector, session: session)
        }
        Window("Derby Help", id: HelpView.windowID) { HelpView().preferredColorScheme(.light) }
    }
}

import SwiftUI

struct ManagementView: View {
    @Bindable var navigation: AppNavigation
    @Bindable var session: EventSession
    var projector: ProjectorHost?

    var body: some View {
        Group {
            if session.engine == nil {
                WelcomeView(session: session)
            } else {
                eventSplitView
            }
        }
        .navigationTitle(session.branding.windowTitle)
        .sheet(isPresented: $session.isCreatingEvent) { CreateEventView(session: session) }
        .sheet(isPresented: $session.isRestoringBackup) { RestoreBackupView(session: session) }
        .alert(
            "Synced location",
            isPresented: Binding(
                get: { session.pendingOpen != nil }, set: { if !$0 { session.cancelPendingOpen() } })
        ) {
            Button("Open Anyway") { session.confirmPendingOpen() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(session.pendingOpen?.warning.message ?? "")
        }
        .alert(
            "Event", isPresented: Binding(get: { session.lastError != nil }, set: { _ in session.lastError = nil })
        ) {
            Button("OK") {}
        } message: {
            Text(session.lastError?.message ?? "")
        }
        .frame(minWidth: 1000, minHeight: 640)
    }

    private var eventSplitView: some View {
        NavigationSplitView {
            EventSidebar(navigation: navigation, branding: session.branding)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 280)
        } detail: {
            Group {
                if navigation.selection == .raceControl {
                    RaceControlHost(engine: session.engine, display: session.display, projector: projector)
                } else if navigation.selection == .settings {
                    SettingsHost(engine: session.engine)
                } else if navigation.selection == .roster {
                    RosterHost(engine: session.engine)
                } else if navigation.selection == .judging {
                    JudgingHost(engine: session.engine)
                } else if navigation.selection == .schedule {
                    ScheduleHost(engine: session.engine)
                } else if navigation.selection == .timerDisplay {
                    TimerHost(
                        hub: session.timerHub, ports: session.serialPorts, engine: session.engine,
                        display: session.display, projector: projector)
                } else {
                    PlaceholderScreen(screen: navigation.selection)
                }
            }
            .alert(
                "Show this scene?",
                isPresented: Binding(get: { session.display?.pendingPick != nil }, set: { _ in })
            ) {
                Button("Show Anyway") { session.display?.confirmPendingPick() }
                Button("Cancel", role: .cancel) { session.display?.cancelPendingPick() }
            } message: {
                Text(session.display?.pendingPick?.message ?? "")
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if SimulatorLabel.isShown(
                    on: navigation.selection, simulatorActive: session.timerHub?.isSimulatorActive == true)
                {
                    SimulatorBanner()
                }
            }
        }
    }
}

struct EventSidebar: View {
    @Bindable var navigation: AppNavigation
    let branding: EventBranding

    var body: some View {
        List(SidebarScreen.allCases, selection: $navigation.selection) { screen in
            Label(screen.title, systemImage: screen.systemImage)
                .tag(screen)
        }
        .safeAreaInset(edge: .top) { EventSidebarHeader(branding: branding) }
    }
}

struct PlaceholderScreen: View {
    let screen: SidebarScreen

    var body: some View {
        Text(screen.title.uppercased())
            .font(.custom(Theme.fontFamily, size: 28).weight(.bold))
            .foregroundStyle(Theme.color(.ink))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.color(.paper))
    }
}

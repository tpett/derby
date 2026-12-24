import SwiftUI

struct WelcomeView: View {
    static let newEventHelp = "Create a new event (\(AppShortcut.newEvent.chord.hint))"

    let session: EventSession

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("WORTHY DERBY")
                .font(CondensedFont.font(size: 40))
                .foregroundStyle(Theme.color(.ink))
            HStack(spacing: 12) {
                Button("New Event…") { session.beginCreate() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .help(Self.newEventHelp)
                Button("Open Event…") { session.chooseAndOpenEvent() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Open an existing event folder (⌘O)")
                Button("Restore From Backup…") { session.beginRestore() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Rebuild an event from a backup (⌥⌘R)")
            }
            RecentEventsList(session: session)
            Spacer()
        }
        .padding(48)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .background(Theme.color(.paper))
    }
}

struct RecentEventsList: View {
    let session: EventSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent events")
                .font(Theme.font(size: 13, weight: .bold))
                .foregroundStyle(Theme.color(.ink))
            if session.recents.urls.isEmpty {
                Text("No recent events yet.")
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(session.recents.urls, id: \.path) { url in
                Button {
                    session.requestOpen(url)
                } label: {
                    VStack(alignment: .leading) {
                        Text(url.deletingPathExtension().lastPathComponent)
                        Text(url.deletingLastPathComponent().path)
                            .font(Theme.font(size: 12))
                            .foregroundStyle(Theme.color(.inkMuted))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TargetRowButtonStyle())
                .help("Open \(url.path)")
            }
        }
    }
}

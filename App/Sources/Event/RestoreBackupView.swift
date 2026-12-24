import SwiftUI

struct RestoreBackupView: View {
    let session: EventSession
    @State private var model: RestoreModel
    @Environment(\.dismiss) private var dismiss

    init(session: EventSession) {
        self.session = session
        _model = State(initialValue: session.makeRestoreModel())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Restore From Backup")
                .font(CondensedFont.font(size: 28))
            sourceRow
            backupList
            if let error = model.error {
                VStack(alignment: .leading, spacing: 4) {
                    Text(error.summary).font(Theme.font(size: 13, weight: .bold))
                    Text(error.remediation)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.color(.chipAttentionBackground))
                .foregroundStyle(Theme.color(.chipAttentionText))
                .accessibilityElement(children: .combine)
            }
            targetFields
            HStack {
                Spacer()
                Button("Cancel") {
                    Task {
                        await model.cancel()
                        dismiss()
                    }
                }
                .buttonStyle(RosterButtonStyle())
                .keyboardShortcut(.cancelAction)
                .help(isBusy ? "Stop restoring; nothing is published" : "Close without restoring")
                Button("Restore") {
                    Task { if await model.restore() { dismiss() } }
                }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canRestore)
                .help(model.disabledReason ?? "Restore this backup as a new event and open it")
            }
        }
        .padding(24)
        .frame(width: 640)
        .interactiveDismissDisabled(isBusy)
        .task { await model.load() }
    }

    private var isBusy: Bool { model.phase == .restoring }

    private var sourceRow: some View {
        HStack {
            Text(model.destination?.folder.path ?? "No backup folder is set")
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Choose Backup Folder…") {
                if let folder = EventPanels.chooseBackupFolder(startingAt: model.destination?.folder) {
                    Task { await model.use(folder: folder) }
                }
            }
            .buttonStyle(RosterButtonStyle())
            .disabled(isBusy)
            .help("Restore from a backup folder other than the configured one")
        }
    }

    private var backupList: some View {
        List(
            selection: Binding(get: { model.selection }, set: { model.select($0) })
        ) {
            ForEach(model.rows) { row in
                RestoreRowView(row: row)
                    .tag(row.id)
            }
        }
        .frame(height: 220)
        .disabled(isBusy)
        .overlay {
            if let message = model.emptyMessage {
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.color(.inkMuted))
                    .padding()
            }
        }
    }

    private var targetFields: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Restore as").font(Theme.font(size: 13, weight: .bold))
            TextField("Event name", text: $model.name)
                .font(Theme.font(size: 17))
                .rosterField()
                .accessibilityLabel("Name of the restored event")
                .disabled(isBusy)
            HStack {
                Text(model.parent.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Choose…") {
                    if let chosen = EventPanels.chooseParentFolder(startingAt: model.parent) {
                        model.chooseParent(chosen)
                    }
                }
                .buttonStyle(RosterButtonStyle())
                .disabled(isBusy)
                .help("Choose a different folder for the restored event")
            }
            if let warning = model.warning {
                VStack(alignment: .leading, spacing: 8) {
                    Text(warning.message)
                    TargetToggle("Use this location anyway", isOn: $model.acknowledgedWarning)
                        .disabled(isBusy)
                }
                .padding(12)
                .background(Theme.color(.chipAttentionBackground))
                .foregroundStyle(Theme.color(.chipAttentionText))
            }
            if let reason = model.disabledReason {
                Text(reason)
                    .font(Theme.font(size: 12))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }
}

private struct RestoreRowView: View {
    let row: RestoreModel.Row

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(row.title)
                if let problem = row.problem {
                    Text(problem).font(Theme.font(size: 12)).foregroundStyle(Theme.color(.chipAttentionText))
                }
            }
            Spacer()
            Text(row.timeText)
            Text(row.sizeText).foregroundStyle(Theme.color(.inkMuted))
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.title), \(row.timeText), \(row.sizeText)\(row.problem.map { ", \($0)" } ?? "")")
    }
}

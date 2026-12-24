import SwiftUI

struct AuditView: View {
    @State private var model: AuditLogModel

    init(provider: any AuditEntryProviding) {
        _model = State(initialValue: AuditLogModel(provider: provider))
    }

    var body: some View {
        Group {
            switch model.state {
            case .idle,
                .loading where model.groups.isEmpty:
                ProgressView()
            case .failed where model.groups.isEmpty:
                Text("The audit log could not be loaded.")
            default:
                if model.groups.isEmpty {
                    Text("No changes recorded yet.")
                } else {
                    VStack(spacing: 0) {
                        if model.showsRefreshFailure {
                            RefreshFailureBanner { Task { await model.load() } }
                        }
                        List(model.groups) { group in
                            AuditGroupRow(group: group)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.color(.paper))
        .task { await model.load() }
        .toolbar {
            Button("Reload", systemImage: "arrow.clockwise") { Task { await model.load() } }
                .keyboardShortcut(AppShortcut.auditReload)
                .disabled(model.state == .loading)
                .help(model.state == .loading ? "Loading the audit log" : "Reload the audit log")
        }
        .navigationTitle("Audit Log")
    }
}

private struct AuditGroupRow: View {
    let group: AuditGroup

    var body: some View {
        TargetDisclosure(title: "\(group.summary), \(group.timestamp)") {
            ForEach(group.rows.indices, id: \.self) { index in
                let row = group.rows[index]
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.field.map { "\(row.target) · \($0)" } ?? row.target)
                    if row.field != nil {
                        Text("\(row.old) → \(row.new)").foregroundStyle(.secondary)
                    }
                    if let reason = row.reason {
                        Text("Reason: \(reason)").foregroundStyle(.secondary)
                    }
                }
            }
        } label: {
            HStack {
                Text(group.summary)
                Spacer()
                Text(group.timestamp).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

private struct RefreshFailureBanner: View {
    let reload: () -> Void

    var body: some View {
        HStack {
            Label("Refresh failed. Showing the last loaded entries.", systemImage: "exclamationmark.triangle")
            Spacer()
            Button("Reload", action: reload)
        }
        .padding(8)
        .background(.yellow.opacity(0.25))
    }
}

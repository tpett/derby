import SwiftUI

struct CreateEventView: View {
    let session: EventSession
    @State private var form: CreateEventForm
    @Environment(\.dismiss) private var dismiss

    init(session: EventSession) {
        self.session = session
        _form = State(initialValue: session.makeCreateForm())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Event")
                .font(CondensedFont.font(size: 28))
            TextField("Event name", text: $form.title)
                .font(Theme.font(size: 17))
                .rosterField()
                .accessibilityLabel("Event name")
            VStack(alignment: .leading, spacing: 4) {
                Text("Location").font(Theme.font(size: 13, weight: .bold))
                HStack {
                    Text(form.parent.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Choose…") {
                        if let chosen = EventPanels.chooseParentFolder(startingAt: form.parent) {
                            form.parent = chosen
                        }
                    }
                    .buttonStyle(RosterButtonStyle())
                    .help("Choose a different folder for the event")
                }
                if let folder = form.folderURL {
                    Text(folder.lastPathComponent)
                        .font(Theme.font(size: 12))
                        .foregroundStyle(Theme.color(.inkMuted))
                }
            }
            if let warning = form.warning {
                VStack(alignment: .leading, spacing: 8) {
                    Text(warning.message)
                    TargetToggle("Use this location anyway", isOn: $form.acknowledgedWarning)
                }
                .padding(12)
                .background(Theme.color(.chipAttentionBackground))
                .foregroundStyle(Theme.color(.chipAttentionText))
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Create") {
                    if session.attemptCreate(form) { dismiss() }
                }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(!form.canCreate)
                .help(form.disabledReason ?? "Create the event")
            }
        }
        .padding(24)
        .frame(width: 520)
        .alert(
            session.createError?.title ?? "Couldn’t Create Event",
            isPresented: Binding(
                get: { session.createError != nil }, set: { _ in session.createError = nil })
        ) {
            Button("OK") {}
        } message: {
            Text(session.createError?.message ?? "")
        }
    }
}

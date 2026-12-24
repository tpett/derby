import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import UniformTypeIdentifiers

struct SettingsScreen: View {
    @State private var model: SettingsModel
    @State private var showsAudit = false
    private let engine: RaceEngine

    init(engine: RaceEngine) {
        self.engine = engine
        _model = State(initialValue: Self.makeModel(engine: engine))
    }

    static func makeModel(engine: RaceEngine) -> SettingsModel {
        SettingsModel(engine: engine, timerTimeout: EngineTimerTimeout(engine: engine))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 24) {
                        BrandingSection(model: model)
                        WelcomeTimesSection(model: model)
                    }
                    VStack(spacing: 24) {
                        RaceRulesSection(model: model)
                        LevelsSection(model: model)
                        RaceControlSection(model: model)
                        ProjectorSection(model: model)
                        BackupsSection(model: model)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Event Settings")
        .toolbar {
            Button("Audit Log", systemImage: "list.bullet.clipboard") { showsAudit = true }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .help("Show every change made to this event (Shift-Command-L)")
        }
        .onDisappear { model.cancelLogoChange() }
        .sheet(isPresented: $showsAudit) {
            AuditSheet(provider: EngineAuditProvider(store: engine.store))
        }
        .sheet(isPresented: confirmationBinding) {
            ScoringConfirmation(model: model)
        }
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { model.pending != nil }, set: { _ in })
    }

    private var header: some View {
        HStack {
            Text("EVENT SETTINGS")
                .font(CondensedFont.font(size: 48, weight: 800))
            Spacer()
            StatusPill(status: model.status)
        }
    }
}

private struct AuditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let provider: any AuditEntryProviding

    var body: some View {
        NavigationStack {
            AuditView(provider: provider)
                .toolbar {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .help("Close the audit log (Escape)")
                }
        }
        .frame(minWidth: 720, minHeight: 520)
    }
}

private struct ScoringConfirmation: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Change scoring after racing started?")
                .font(.title2.weight(.bold))
            Text("Standings will change. These settings are affected:")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.pendingLines, id: \.self) { Text($0) }
            }
            HStack {
                Spacer()
                Button("Keep current scoring") { model.cancelPending() }
                    .keyboardShortcut(.cancelAction)
                    .help("Leave the scoring settings as they are (Escape)")
                Button("Change scoring") { model.confirmPending() }
                    .keyboardShortcut(.defaultAction)
                    .help("Apply the change and recalculate standings (Return)")
            }
        }
        .padding(24)
        .frame(width: 460)
        .interactiveDismissDisabled()
    }
}

private struct StatusPill: View {
    let status: SettingsModel.Status

    var body: some View {
        let (text, background, foreground): (String, ThemeToken, ThemeToken) =
            switch status {
            case .saved: ("All changes saved", .chipGoodBackground, .chipGoodText)
            case .needsAttention(let count):
                (
                    count == 1 ? "1 field needs attention" : "\(count) fields need attention",
                    .chipFailedBackground, .chipFailedText
                )
            case .awaitingConfirmation:
                ("Waiting for your confirmation", .chipAttentionBackground, .chipAttentionText)
            }
        Text(text)
            .font(Theme.font(size: 15, weight: .semibold))
            .foregroundStyle(Theme.color(foreground))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.color(background), in: Capsule())
    }
}

enum SettingsLayout {
    static let minControlHeight: CGFloat = 44
}

struct SettingsButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(size: 16, weight: .semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: SettingsLayout.minControlHeight)
            .foregroundStyle(Theme.color(.navy))
            .background(
                RoundedRectangle(cornerRadius: 10).stroke(Theme.color(.navy), lineWidth: 2)
            )
            .background(
                configuration.isPressed ? Theme.color(.cardLine) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title.uppercased())
                .font(CondensedFont.font(size: 28, weight: 700))
            content
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(.card), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.color(.cardLine)))
    }
}

struct SettingsTextField: View {
    let label: String
    @Binding var text: String
    let field: SettingsFieldID
    let model: SettingsModel
    var help: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(Theme.font(size: 17))
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(Theme.color(.inputWhite), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(
                        Theme.color(model.errors[field] == nil ? .fieldLine : .red), lineWidth: 2)
                )
                .focused($focused)
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { model.commit(field) }
                }
                .onSubmit { model.commit(field) }
                .onDisappear { model.commit(field) }
                .help(help)
                .accessibilityLabel(label)
            FieldError(message: model.errors[field])
        }
    }
}

struct FieldError: View {
    let message: String?

    var body: some View {
        if let message {
            Text(message)
                .font(Theme.font(size: 14))
                .foregroundStyle(Theme.color(.red))
        }
    }
}

struct SettingsToggle: View {
    let label: String
    let isOn: Bool
    let model: SettingsModel
    let field: SettingsFieldID
    var disabledReason: String?
    let set: @MainActor (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(
                label,
                isOn: Binding(get: { isOn }, set: set)
            )
            .toggleStyle(.checkbox)
            .font(Theme.font(size: 16, weight: .medium))
            .frame(minHeight: SettingsLayout.minControlHeight, alignment: .leading)
            .contentShape(Rectangle())
            .disabled(disabledReason != nil)
            .help(disabledReason ?? label)
            FieldError(message: model.errors[field])
        }
    }
}

struct SettingsNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.font(size: 14))
            .foregroundStyle(Theme.color(.inkMuted))
            .fixedSize(horizontal: false, vertical: true)
    }
}

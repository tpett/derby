import AppKit
import DerbyTimer
import SwiftUI
import UniformTypeIdentifiers

struct TimerLabView: View {
    @Bindable var model: TimerLabModel
    var close: () -> Void = {}
    @State private var departure: ExitRegistration?
    @Environment(\.departureRegistry) private var departures

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 24) {
                        CaptureCard(model: model)
                        ResultsCard(model: model)
                    }
                    VStack(spacing: 24) {
                        ProfileCard(model: model)
                        TimerProfileEditor(model: model)
                    }
                }
                .padding(32)
            }
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .task {
            while !Task.isCancelled {
                await model.refreshCapture()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onAppear {
            model.closeHandler = close
            departure = departures?.register(model)
        }
        .background(ExitGuardInstaller(model: model))
        .onDisappear {
            Task { await model.stopCapture() }
            departure.map { departures?.unregister($0) }
            departure = nil
        }
        .interactiveDismissDisabled(model.isDirty)
        .alert(
            "Save changes to \(model.draft.name)?",
            isPresented: Binding(
                get: { model.pendingChange != nil }, set: { if !$0 { model.cancelPendingChange() } })
        ) {
            if model.canSaveBeforeLeaving { Button("Save") { model.saveAndContinue() } }
            Button("Discard", role: .destructive) { model.discardAndContinue() }
            Button("Cancel", role: .cancel) { model.cancelPendingChange() }
        } message: {
            Text(
                model.canSaveBeforeLeaving
                    ? "Your edits to this profile are not saved yet."
                    : "Your edits have problems, so they cannot be saved. Discard them or go back and fix them.")
        }
        .alert(
            "Delete \(model.draft.name)?",
            isPresented: Binding(get: { model.isConfirmingDelete }, set: { if !$0 { model.cancelDelete() } })
        ) {
            Button("Delete", role: .destructive) { model.confirmDelete() }
            Button("Cancel", role: .cancel) { model.cancelDelete() }
        } message: {
            Text("The saved profile file is removed from this Mac. An event that uses it keeps its own copy.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TIMER LAB").font(CondensedFont.font(size: 44, weight: 800))
                Text("See what the timer sends, then teach the app to read it. No code change needed.")
                    .font(Theme.font(size: 15)).foregroundStyle(Theme.color(.inkMuted))
            }
            Spacer()
            Button("Done") { model.close() }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut(.cancelAction)
                .help("Close the Timer Lab (Escape)")
        }
        .padding(.horizontal, 32)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }
}

private struct ProfileCard: View {
    @Bindable var model: TimerLabModel

    var body: some View {
        RosterCard {
            Text("TIMER PROFILE").font(CondensedFont.font(size: 28, weight: 700))
            TargetPicker(
                title: "Profile",
                selection: Binding(get: { model.selectedID }, set: { model.select($0) }),
                options: model.profiles.map { TargetOption($0.id, label(for: $0)) })
            Text(eventLine).font(Theme.font(size: 15, weight: .semibold))
            HStack(spacing: 12) {
                Button("Use for this event") { model.useForEvent() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .disabled(model.useDisabledReason != nil)
                    .help(model.useDisabledReason ?? "Store this profile in the event; the timer driver reads it")
                Button("Duplicate") { model.duplicate() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Make an editable copy, saved on this Mac")
                Button("Save") { model.save() }
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut(AppShortcut.timerLabSave)
                    .disabled(model.saveDisabledReason != nil)
                    .help(model.saveDisabledReason ?? "Save this profile on this Mac (Command-S)")
                Button("Delete") { model.requestDelete() }
                    .buttonStyle(RosterButtonStyle(kind: .destructive))
                    .disabled(model.deleteDisabledReason != nil)
                    .help(model.deleteDisabledReason ?? "Delete this saved profile")
            }
            HStack(spacing: 12) {
                Button("Import…") { runImport() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Add a profile file someone sent you")
                Button("Export…") { runExport() }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.exportDisabledReason != nil)
                    .help(model.exportDisabledReason ?? "Save this profile as a file to share")
                if model.activeProfile != nil {
                    Button("Stop using a profile") { model.clearEventProfile() }
                        .buttonStyle(RosterButtonStyle())
                        .disabled(model.clearDisabledReason != nil)
                        .help(model.clearDisabledReason ?? "Remove the profile from this event")
                }
            }
            ForEach(model.problems, id: \.fileName) { problem in
                Text("\(problem.fileName) could not be read: \(problem.message)")
                    .font(Theme.font(size: 13, weight: .semibold)).foregroundStyle(Theme.color(.red))
            }
            if let error = model.error {
                Text(error).font(Theme.font(size: 15, weight: .semibold)).foregroundStyle(Theme.color(.red))
            } else if let status = model.status {
                Text(status).font(Theme.font(size: 15)).foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }

    private var eventLine: String {
        model.activeProfile.map { "This event uses: \($0.name)" } ?? "No profile is chosen for this event yet."
    }

    private func label(for profile: TimerProfile) -> String {
        BuiltInTimerProfiles.profile(id: profile.id) != nil ? "\(profile.name) (built in)" : profile.name
    }

    private func runImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.importProfile(from: url)
    }

    private func runExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(model.draft.id).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportProfile(to: url)
    }
}

private struct CaptureCard: View {
    @Bindable var model: TimerLabModel

    var body: some View {
        RosterCard {
            Text("TIMER BYTES").font(CondensedFont.font(size: 28, weight: 700))
            HStack(spacing: 12) {
                if model.isCapturing {
                    Button("Stop capture") { Task { await model.stopCapture() } }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                } else {
                    Button("Capture from timer") { Task { await model.startCapture() } }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                        .disabled(model.captureDisabledReason != nil)
                        .help(model.captureDisabledReason ?? "Listen on the port at this profile's speed")
                }
                Button("Open file…") { runOpen() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Use a saved timer log or a raw capture")
                Button("Clear") { Task { await model.clearCapture() } }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.capturedBytes.isEmpty)
                    .help("Forget the captured bytes")
            }
            if let reason = model.captureDisabledReason, !model.isCapturing {
                Text(reason).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
            RosterFieldLabel(label: "Or paste bytes") {
                TargetPicker(
                    title: "Paste format", selection: $model.inputFormat,
                    options: CaptureInput.Format.allCases.map { TargetOption($0, $0.title) })
                TextEditor(text: $model.pastedText)
                    .font(Theme.monoFont(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 96)
                    .background(Theme.color(.inputWhite), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.color(.fieldLine), lineWidth: 2))
                    .accessibilityLabel("Pasted bytes")
            }
            Button("Test these bytes") { model.usePastedText() }
                .buttonStyle(RosterButtonStyle())
                .disabled(model.pastedText.isEmpty)
                .help(model.pastedText.isEmpty ? "Paste something first" : "Run the pasted bytes through the profile")
            dump
        }
    }

    private var dump: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HEX AND TEXT").font(Theme.font(size: 13, weight: .bold)).foregroundStyle(Theme.color(.tan))
            ScrollView {
                Text(model.hexRows.isEmpty ? "No bytes yet." : model.hexRows.joined(separator: "\n"))
                    .font(Theme.monoFont(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 200)
            if model.hexTruncated {
                Text("Showing the first \(TimerLabModel.hexByteLimit) bytes.")
                    .font(Theme.font(size: 13)).foregroundStyle(Theme.color(.tan))
            }
        }
        .padding(16)
        .foregroundStyle(Theme.color(.cream))
        .background(Theme.color(.navyDarkest), in: RoundedRectangle(cornerRadius: 12))
    }

    private func runOpen() {
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.loadFile(url) }
    }
}

private struct ResultsCard: View {
    let model: TimerLabModel

    var body: some View {
        RosterCard {
            Text("WHAT THE APP READS").font(CondensedFont.font(size: 28, weight: 700))
            Text(model.summaryText).font(Theme.font(size: 15, weight: .semibold))
            if let failure = model.failureText {
                Text(failure)
                    .font(Theme.monoFont(size: 13))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Theme.color(.chipFailedText))
                    .background(Theme.color(.chipFailedBackground), in: RoundedRectangle(cornerRadius: 10))
                    .textSelection(.enabled)
                    .accessibilityLabel("First line that failed: \(failure)")
            }
            ForEach(model.report.validationIssues, id: \.self) { issue in
                Text(issue.message).font(Theme.font(size: 14, weight: .semibold)).foregroundStyle(Theme.color(.red))
            }
            if !model.resultRows.isEmpty { rows }
            if !model.lineRows.isEmpty { lines }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LANE TIMES").font(Theme.font(size: 13, weight: .bold)).foregroundStyle(Theme.color(.inkMuted))
            ForEach(model.resultRows) { row in
                HStack {
                    Text("Result \(row.heat)").font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
                    Text("Sensor \(row.sensor)").font(Theme.font(size: 16, weight: .semibold))
                    Spacer()
                    Text("place \(row.placeText)").font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
                    Text(row.microsecondsText).font(Theme.monoFont(size: 13)).foregroundStyle(Theme.color(.inkMuted))
                    Text(row.timeText).font(Theme.font(size: 18, weight: .bold).monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LINE BY LINE").font(Theme.font(size: 13, weight: .bold)).foregroundStyle(Theme.color(.inkMuted))
            ForEach(model.lineRows) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(line.number)").font(Theme.monoFont(size: 12)).foregroundStyle(Theme.color(.inkMuted))
                        .frame(width: 28, alignment: .trailing)
                    Text(line.text).font(Theme.monoFont(size: 13)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(line.detail)
                        .font(Theme.font(size: 13, weight: line.kind == .failed ? .bold : .regular))
                        .foregroundStyle(Theme.color(line.kind == .failed ? .red : .inkMuted))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

import AppKit
import DerbyTimer
import SwiftUI
import UniformTypeIdentifiers

struct TimerScreen: View {
    @State private var model: TimerScreenModel
    @State private var projector: ProjectorPanelModel?
    @State private var lab: TimerLabModel?
    @State private var labRevision = 0
    let navigation: AppNavigation

    init(
        navigation: AppNavigation, hub: TimerHub, ports: any SerialPortListing = DeviceDirectoryPorts(),
        projector: ProjectorPanelModel? = nil
    ) {
        self.navigation = navigation
        _projector = State(initialValue: projector)
        _model = State(
            initialValue: TimerScreenModel(
                hub: hub, logWriter: AtomicTimerLogWriter(), ports: ports))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let error = model.error {
                    Text(error)
                        .font(Theme.font(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.color(.chipFailedText))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.color(.chipFailedBackground), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("Error: \(error)")
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 24) {
                        TimerConnectionCard(model: model)
                        TimerProfileCard(
                            profileName: profileName, openLab: openLab)
                        TestRunCard(model: model)
                        LaneMappingCard(model: model)
                    }
                    VStack(spacing: 24) {
                        RawLogCard(model: model)
                        if let projector { ProjectorDisplayCard(model: projector) }
                        NoticesCard(model: model)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Timer & Display")
        .onChange(of: navigation.timerLabRequested, initial: true) {
            if navigation.consumeTimerLabRequest(), lab == nil { openLab() }
        }
        .task {
            while !Task.isCancelled {
                model.refreshLog()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear {
            model.leave()
        }
        .sheet(
            isPresented: Binding(get: { lab != nil }, set: { if !$0 { lab = nil } }),
            onDismiss: { labRevision += 1 },
            content: {
                if let lab {
                    TimerLabView(model: lab, close: { self.lab = nil })
                        .frame(minWidth: 1120, idealWidth: 1240, minHeight: 760, idealHeight: 900)
                }
            })
    }

    private var profileName: String? {
        _ = labRevision
        return model.eventProfileName
    }

    private func openLab() {
        lab = model.makeLab(store: TimerProfileStore(directory: TimerProfileLocation.directory))
    }

    private var header: some View {
        HStack {
            Text("TIMER & DISPLAY")
                .font(CondensedFont.font(size: 48, weight: 800))
            Spacer()
            let connected: Bool = {
                if case .connected = model.timerState.connection { return true }
                return false
            }()
            Text(model.connectionSummary)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(connected ? .chipGoodText : .chipNeutralText))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Theme.color(connected ? .chipGoodBackground : .chipNeutralBackground), in: Capsule())
        }
    }
}

private struct TimerConnectionCard: View {
    let model: TimerScreenModel

    var body: some View {
        RosterCard {
            Text("TIMER CONNECTION").font(CondensedFont.font(size: 28, weight: 700))
            HStack(spacing: 8) {
                choiceButton("Manual entry", .manual, disabled: nil)
                choiceButton("Simulator", .simulator, disabled: nil)
                choiceButton("Track timer (USB)", .usb, disabled: model.serialUnavailableReason)
            }
            if let reason = model.switchDisabledReason {
                Text(reason).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
            portRow
            if let detail = model.connectionDetail {
                Text(detail).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
            HStack(spacing: 12) {
                Button("Test connection") { Task { await model.testConnection() } }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .keyboardShortcut(AppShortcut.testConnection)
                    .disabled(model.testConnectionDisabledReason != nil)
                    .help(
                        model.testConnectionDisabledReason
                            ?? "Reconnect and report what arrives in 5 seconds (Command-T)")
                Button("Disconnect") { Task { await model.select(.manual) } }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.choice == .manual || model.switchDisabledReason != nil)
                    .help(model.switchDisabledReason ?? "Detach the timer and enter times by hand")
            }
            switch model.connectionTest {
            case .idle: EmptyView()
            case .running:
                Text("Listening for 5 seconds…").font(Theme.font(size: 15, weight: .semibold))
            case .finished(let report):
                Text(report.summary).font(Theme.font(size: 15, weight: .semibold))
            }
        }
    }

    private var portLocked: String? {
        model.choice == .usb ? "Disconnect the timer before choosing another port." : nil
    }

    private var portRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                RosterFieldLabel(label: "Serial port") {
                    TargetPicker(
                        title: "Serial port",
                        selection: Binding(
                            get: { model.selectedPort ?? "" }, set: { model.selectPort($0) }),
                        options: portOptions
                    )
                    .disabled(portLocked != nil || model.detectedPorts.isEmpty)
                    .help(portLocked ?? "The USB serial port the track timer is plugged into")
                }
                Button("Refresh ports") { model.refreshPorts() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Look for newly plugged-in serial ports")
            }
            TargetToggle(
                "Show Bluetooth and system ports",
                isOn: Binding(get: { model.showSystemPorts }, set: { model.setShowSystemPorts($0) })
            )
            .help("Bluetooth and debug ports are hidden because no track timer uses them")
            if model.detectedPorts.isEmpty {
                Text("No USB serial ports found.").font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }

    private var portOptions: [TargetOption<String>] {
        var names = model.detectedPorts
        if let chosen = model.selectedPort, !names.contains(chosen) { names.insert(chosen, at: 0) }
        return names.map { TargetOption($0, ($0 as NSString).lastPathComponent) }
    }

    private func choiceButton(_ title: String, _ choice: TimerChoice, disabled: String?) -> some View {
        let selected = model.choice == choice
        return Button(title) {
            Task { await model.select(choice) }
        }
        .buttonStyle(RosterButtonStyle(kind: selected ? .primary : .secondary))
        .disabled(disabled != nil || (!selected && model.switchDisabledReason != nil))
        .help(disabled ?? model.switchDisabledReason ?? "Use \(title.lowercased()) as the timer")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TimerProfileCard: View {
    let profileName: String?
    let openLab: () -> Void

    var body: some View {
        RosterCard {
            Text("TIMER PROFILE").font(CondensedFont.font(size: 28, weight: 700))
            Text(profileName.map { "This event reads the timer as: \($0)" } ?? "No timer profile is chosen yet.")
                .font(Theme.font(size: 15, weight: .semibold))
            Text("Pick a built-in timer, or capture what the track timer sends and describe it yourself.")
                .font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            Button("Open Timer Lab") { openLab() }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .help("Capture, test and edit timer profiles (\(AppShortcut.timerLab.chord.hint) from any screen)")
        }
    }
}

private struct TestRunCard: View {
    let model: TimerScreenModel

    var body: some View {
        RosterCard {
            Text("TEST RUN").font(CondensedFont.font(size: 28, weight: 700))
            Text("Arms the timer with no heat. Nothing is saved.")
                .font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            HStack(spacing: 12) {
                Button("Test run") { model.beginTestRun() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .keyboardShortcut(AppShortcut.testRun)
                    .disabled(model.testRunDisabledReason != nil)
                    .help(model.testRunDisabledReason ?? "Arm the timer and show raw lane times (Shift-Command-R)")
                Button("Stop") { model.stopTestRun() }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(!model.canStopTestRun)
                    .help(model.canStopTestRun ? "End the test run" : "No test run is active")
                if model.canSimulateRun {
                    Button("Simulate run") { Task { await model.simulateRun() } }
                        .buttonStyle(RosterButtonStyle())
                        .keyboardShortcut(AppShortcut.simulateRun)
                        .disabled(model.simulateRunDisabledReason != nil)
                        .help(
                            model.simulateRunDisabledReason
                                ?? "Have the simulator race the armed lanes (Shift-Command-G)")
                }
            }
            if model.isTestRunActive {
                ForEach(model.testRunRows) { row in
                    HStack {
                        Text(row.label).font(Theme.font(size: 16, weight: .semibold))
                        if let sensor = row.sensor, row.lane != nil {
                            Text("sensor \(sensor)").font(Theme.font(size: 14))
                                .foregroundStyle(Theme.color(.inkMuted))
                        }
                        Spacer()
                        Text(row.timeText).font(Theme.font(size: 18, weight: .bold).monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct LaneMappingCard: View {
    let model: TimerScreenModel

    var body: some View {
        RosterCard {
            Text("LANE MAPPING").font(CondensedFont.font(size: 28, weight: 700))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(model.mappingRows) { row in
                    RosterFieldLabel(label: "Lane \(row.lane) reads from") {
                        TargetPicker(
                            title: "Lane \(row.lane) reads from",
                            selection: Binding(
                                get: { row.sensor }, set: { model.assign(sensor: $0, toLane: row.lane) }),
                            options: model.sensorChoices.map { TargetOption($0, "Sensor \($0)") }
                        )
                        .help("Choosing a sensor another lane uses swaps the two lanes")
                    }
                }
            }
            TargetToggle(
                "Reverse lane order on screen",
                isOn: Binding(get: { model.reverseLaneOrder }, set: { model.setReverseLaneOrder($0) })
            )
            .help("Changes only the order of rows on Now Racing")
            Text(model.laneOrderPreview).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
        }
    }
}

private struct RawLogCard: View {
    let model: TimerScreenModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("RAW SERIAL LOG").font(CondensedFont.font(size: 28, weight: 700))
            ScrollView {
                Text(model.logLines.isEmpty ? "No timer traffic yet." : model.logLines.joined(separator: "\n"))
                    .font(Theme.monoFont(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 280)
            .padding(14)
            .background(Theme.color(.navyDarkest), in: RoundedRectangle(cornerRadius: 10))
            Text("Showing the latest 500 lines. Everything is stored.")
                .font(Theme.font(size: 13)).foregroundStyle(Theme.color(.tan))
            HStack(spacing: 12) {
                Button("Clear") { model.clearLog() }
                    .buttonStyle(RosterButtonStyle(kind: .onDark))
                    .keyboardShortcut(AppShortcut.clearLog)
                    .help("Clear this view. The stored log is kept (Command-K)")
                Button("Save log") { save() }
                    .buttonStyle(RosterButtonStyle(kind: .onDark))
                    .keyboardShortcut(AppShortcut.saveLog)
                    .disabled(model.saveLogDisabledReason != nil)
                    .help(model.saveLogDisabledReason ?? "Save the whole stored log as a text file (Shift-Command-S)")
            }
            if let status = model.logStatus {
                Text(status).font(Theme.font(size: 13)).foregroundStyle(Theme.color(.tan))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.color(.cream))
        .background(Theme.color(.navyDeep), in: RoundedRectangle(cornerRadius: 16))
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "timer-log.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.saveLog(to: url) }
    }
}

private struct NoticesCard: View {
    let model: TimerScreenModel

    var body: some View {
        RosterCard {
            HStack {
                Text("TIMER MESSAGES").font(CondensedFont.font(size: 28, weight: 700))
                Spacer()
                Button("Clear") { model.clearNotices() }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.notices.isEmpty)
                    .help(model.notices.isEmpty ? "There are no messages" : "Dismiss every message")
            }
            if model.notices.isEmpty {
                Text("Nothing to report.").font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(model.notices) { Text($0.text).font(Theme.font(size: 15)) }
        }
    }
}

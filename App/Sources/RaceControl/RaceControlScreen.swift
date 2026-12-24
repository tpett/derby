import DerbyCore
import DerbyEngine
import SwiftUI

struct RaceControlScreen: View {
    @State private var model: RaceControlModel
    @FocusState private var focus: FocusField?
    @State private var panel: ProjectorPanelModel
    private let display: PublicDisplayController?
    private let projector: ProjectorHost?

    init(engine: RaceEngine, display: PublicDisplayController? = nil, projector: ProjectorHost? = nil) {
        _model = State(initialValue: RaceControlModel(engine: engine))
        _panel = State(initialValue: ProjectorPanelModel(engine: engine, display: display, host: projector))
        self.display = display
        self.projector = projector
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let message = model.message {
                    Text(message.text)
                        .font(Theme.font(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.color(message.isError ? .red : .chipGoodText))
                        .accessibilityLabel(message.isError ? "Error: \(message.text)" : message.text)
                }
                if let warning = projector?.warning {
                    ProjectorWarningCard(warning: warning, action: panel.warningAction)
                }
                if let notice = model.interruptedHeatNotice {
                    InterruptedHeatCard(notice: notice) { try? model.engine.acknowledgeInterruptedHeatRecovery() }
                }
                BannerCard(model: model)
                PromptsCard(model: model)
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 24) {
                        CurrentHeatCard(model: model, focus: $focus, displayTakesKeys: display?.takesKeys ?? false)
                        StageNextCard(model: model)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 24) {
                        ProjectorPanelCard(model: panel)
                        TiesCard(model: model)
                        CompletedHeatsCard(model: model, focus: $focus)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Race Control")
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.space, .return, .leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard RaceControlKeys.routesToDisplay(focus: focus), let display,
                let key = RaceControlKeys.displayKey(for: press.key)
            else { return .ignored }
            return display.handle(key) ? .handled : .ignored
        }
        .onChange(of: PromptTrigger(model: model)) {
            model.reconcileTimerResult()
            model.refreshPrompts()
        }
        .alert(
            "Re-run this heat?",
            isPresented: Binding(
                get: { model.confirmingRerun != nil }, set: { if !$0 { model.cancelRerun() } })
        ) {
            Button("Re-run heat") { model.confirmRerun() }
            Button("Cancel", role: .cancel) { model.cancelRerun() }
        } message: {
            Text("A new one-off heat with the same cars in the same lanes is added to the queue.")
        }
    }
}

extension RaceControlScreen {
    fileprivate var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("RACE CONTROL").font(CondensedFont.font(size: 48, weight: 800))
                Spacer()
                CommandButton(model: model, command: .rerun)
            }
            let indicator = model.timerIndicator
            Text(indicator.text)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(indicator.isProblem ? .chipFailedText : .inkMuted))
                .accessibilityLabel(indicator.text)
            let backup = model.backupLine
            Text(backup.text)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(backup.tone == .problem ? .chipFailedText : .inkMuted))
                .accessibilityLabel("Backups: \(backup.text)")
            Text(panel.headerLine)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(panel.windowStatus.tone == .warning ? .chipFailedText : .inkMuted))
                .accessibilityLabel(panel.headerLine)
        }
    }
}

struct CommandButton: View {
    let model: RaceControlModel
    let command: RaceControlCommand

    var body: some View {
        let blocker = command.blocker(model)
        Button(command.title(model)) { Task { await command.perform(model) } }
            .buttonStyle(RosterButtonStyle(kind: command == .stageNext ? .primary : .secondary))
            .keyboardShortcut(command.key, modifiers: command.modifiers)
            .disabled(blocker != nil || (command == .stageNext && model.isBusy))
            .help(blocker ?? "\(command.title(model)) (Command-\(command.key.character.uppercased()))")
    }
}

private struct PromptTrigger: Equatable {
    var heat: Int?
    var status: HeatStatus?
    var runs: Int

    @MainActor
    init(model: RaceControlModel) {
        heat = model.current?.id
        status = model.current?.status
        runs = model.snapshot.runs.count
    }
}

private struct BannerCard: View {
    let model: RaceControlModel

    var body: some View {
        let banner = model.banner
        let colors = Self.colors(banner.kind)
        VStack(alignment: .leading, spacing: 6) {
            Text(banner.title).font(Theme.font(size: 24, weight: .bold))
            if let detail = banner.detail { Text(detail).font(Theme.font(size: 16)) }
            if banner.kind == .noResult {
                HStack(spacing: 12) {
                    Button("Keep waiting") { model.keepWaiting() }
                        .buttonStyle(RosterButtonStyle())
                        .help("Keep waiting for the timer's result")
                    Button("Enter by hand") { model.enterByHand() }
                        .buttonStyle(RosterButtonStyle())
                        .help("Type the times for each lane")
                    Button("Re-run heat") { model.rerunCurrent() }
                        .buttonStyle(RosterButtonStyle())
                        .help("Send the heat back to staged (Command-R)")
                }
                .padding(.top, 6)
            }
            if let notice = model.engine.timerState.notices.last {
                Text(TimerMessages.text(for: notice.warning))
                    .font(Theme.font(size: 14, weight: .semibold))
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(Theme.color(colors.1))
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(colors.0), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status: \(banner.title)")
    }

    private static func colors(_ kind: RaceControlBanner.Kind) -> (ThemeToken, ThemeToken) {
        switch kind {
        case .idle: (.chipNeutralBackground, .chipNeutralText)
        case .stage: (.navy, .cream)
        case .arm, .waiting, .running: (.chipAttentionBackground, .chipAttentionText)
        case .review: (.chipGoodBackground, .chipGoodText)
        case .noResult: (.chipFailedBackground, .chipFailedText)
        }
    }
}

private struct PromptsCard: View {
    let model: RaceControlModel

    var body: some View {
        if !model.prompts.isEmpty || !model.makeUpNeeds.isEmpty {
            RosterCard {
                ForEach(model.prompts) { row in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(row.text).font(Theme.font(size: 16, weight: .semibold))
                        HStack {
                            Button(row.confirmLabel) { model.confirm(row) }
                                .buttonStyle(RosterButtonStyle(kind: .primary))
                            Button("Keep result as is") { model.keepAsIs(row) }
                                .buttonStyle(RosterButtonStyle())
                                .help("The Race Judge can choose otherwise")
                        }
                    }
                }
                ForEach(model.makeUpNeeds) { need in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(need.text).font(Theme.font(size: 16, weight: .semibold))
                        HStack {
                            Button("Add make-up heat") { model.scheduleMakeUp(for: need.entry) }
                                .buttonStyle(RosterButtonStyle(kind: .primary))
                            Button("Not now") { model.dismissMakeUp(for: need.entry) }
                                .buttonStyle(RosterButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

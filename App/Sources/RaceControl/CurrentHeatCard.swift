import DerbyCore
import DerbyEngine
import SwiftUI

struct CurrentHeatCard: View {
    let model: RaceControlModel
    @FocusState private var focus: Int?

    var body: some View {
        RosterCard {
            HStack {
                Text("CURRENT HEAT").font(CondensedFont.font(size: 28, weight: 800))
                Spacer()
                if let heat = model.current { HeatStatusChip(status: heat.status) }
            }
            if let heat = model.current {
                Text(model.name(of: heat).text)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
                ForEach(model.lanes) { lane in
                    LaneRow(model: model, lane: lane, focus: $focus)
                }
                if model.swapHeat == heat.id { SwapPicker(model: model, laneCount: model.lanes.count) }
                actions(heat)
            } else {
                Text("No heat is staged. Stage the next heat from Up next.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
        }
        .onChange(of: model.focusLane) { _, lane in if let lane { focus = lane } }
    }

    private func actions(_ heat: ScheduledHeat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button("Accept result") { model.accept() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .modifier(ReturnAccepts(active: RaceControlKeys.returnAccepts(fieldFocused: focus != nil)))
                    .disabled(model.acceptBlocker != nil)
                    .help(model.acceptBlocker ?? "Record this result (Return)")
                Button("Arm gate") { Task { await model.arm() } }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.armBlocker != nil || model.isBusy)
                    .help(model.armBlocker ?? "Arm the timer for this heat")
                Button("Re-run heat") { model.rerunCurrent() }
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.rerunBlocker != nil)
                    .help(model.rerunBlocker ?? "Go back to staged and race again (Command-R)")
            }
            HStack(spacing: 12) {
                Button("Swap lanes") { model.beginSwap(heat: heat.id) }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.swapAvailability(for: heat) != nil)
                    .help(model.swapAvailability(for: heat) ?? "Swap the cars in two lanes")
                Button("Disarm") { model.disarm() }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.disarmBlocker != nil)
                    .help(model.disarmBlocker ?? "Back to staged")
                Button("Unstage") { model.unstage() }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.unstageBlocker != nil)
                    .help(model.unstageBlocker ?? "Put the heat back in the queue")
                Button("Force end") { Task { await model.forceEnd() } }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(model.forceEndBlocker != nil)
                    .help(model.forceEndBlocker ?? "End the running heat early")
            }
            if let blocker = model.acceptBlocker {
                Text(blocker).font(.system(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }
}

private struct ReturnAccepts: ViewModifier {
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active { content.keyboardShortcut(.return, modifiers: []) } else { content }
    }
}

struct HeatStatusChip: View {
    let status: HeatStatus

    var body: some View {
        let colors = Self.colors(status)
        Text(status.rawValue.uppercased())
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Theme.color(colors.1))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Theme.color(colors.0), in: Capsule())
            .accessibilityLabel("Heat status: \(status.rawValue)")
    }

    private static func colors(_ status: HeatStatus) -> (ThemeToken, ThemeToken) {
        switch status {
        case .queued: (.chipNeutralBackground, .chipNeutralText)
        case .staged: (.chipAttentionBackground, .chipAttentionText)
        case .armed, .running: (.orange, .navyDeep)
        case .done: (.chipGoodBackground, .chipGoodText)
        case .voided: (.chipFailedBackground, .chipFailedText)
        }
    }
}

private struct LaneRow: View {
    let model: RaceControlModel
    let lane: RaceControlLane
    var focus: FocusState<Int?>.Binding

    var body: some View {
        HStack(spacing: 12) {
            Text("\(lane.lane)")
                .font(.system(size: 22, weight: .bold))
                .frame(width: 32)
                .accessibilityLabel("Lane \(lane.lane)")
            occupant
            Spacer(minLength: 8)
            if lane.isEditable {
                Text(lane.place.map(String.init) ?? "–")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 32)
                    .accessibilityLabel(lane.place.map { "Place \($0)" } ?? "No place")
                TextField(
                    "Time",
                    text: Binding(get: { lane.time }, set: { model.setTime(lane: lane.lane, $0) })
                )
                .font(.system(size: 18).monospacedDigit())
                .rosterField(invalid: lane.problem != nil && !lane.time.isEmpty)
                .frame(width: 120)
                .focused(focus, equals: lane.lane)
                .onSubmit { focus.wrappedValue = nil }
                .disabled(lane.outcome != .finished)
                .accessibilityLabel("Lane \(lane.lane) time in seconds")
                Picker(
                    "Outcome",
                    selection: Binding(
                        get: { lane.outcome }, set: { model.setOutcome(lane: lane.lane, $0) })
                ) {
                    ForEach([LaneOutcome.finished, .dnf, .jumpedRail, .disabled], id: \.self) {
                        Text(CompletedHeats.label($0)).tag($0)
                    }
                }
                .labelsHidden()
                .frame(width: 140, height: RosterLayout.minControlHeight)
                .accessibilityLabel("Lane \(lane.lane) outcome")
            }
        }
        .frame(minHeight: RosterLayout.fieldHeight)
    }

    @ViewBuilder
    private var occupant: some View {
        switch lane.occupant {
        case .car(let number, let racer):
            VStack(alignment: .leading) {
                Text(number).font(.system(size: 18, weight: .bold))
                Text(racer).font(.system(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
            .accessibilityElement(children: .combine)
        case .empty:
            Text("Empty lane").foregroundStyle(Theme.color(.inkMuted))
        case .absent(let reason):
            Text(reason).foregroundStyle(Theme.color(.chipFailedText))
        }
    }
}

struct SwapPicker: View {
    let model: RaceControlModel
    let laneCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pick two lanes to swap").font(.system(size: 14, weight: .semibold))
            HStack {
                ForEach(1...max(laneCount, 1), id: \.self) { lane in
                    Toggle(
                        "Lane \(lane)",
                        isOn: Binding(
                            get: { model.swapSelection.contains(lane) },
                            set: { _ in model.toggleSwapLane(lane) })
                    )
                    .toggleStyle(.button)
                    .frame(minHeight: RosterLayout.minControlHeight)
                }
            }
            if !model.swapWarningLines.isEmpty {
                ForEach(model.swapWarningLines, id: \.self) { line in
                    Text(line).font(.system(size: 14)).foregroundStyle(Theme.color(.chipAttentionText))
                }
                HStack {
                    Button("Swap anyway") { model.confirmSwapWarnings() }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                    Button("Go back") { model.declineSwapWarnings() }
                        .buttonStyle(RosterButtonStyle())
                }
            } else {
                HStack {
                    Button("Swap") { model.confirmSwap() }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                        .disabled(model.swapBlocker != nil)
                        .help(model.swapBlocker ?? "Swap the two lanes")
                    Button("Cancel") { model.cancelSwap() }
                        .buttonStyle(RosterButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
    }
}

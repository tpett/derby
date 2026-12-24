import DerbyCore
import DerbyEngine
import SwiftUI

struct ScheduleScreen: View {
    @State private var model: ScheduleModel
    @State private var champion: ChampionModel

    init(engine: RaceEngine) {
        _model = State(initialValue: ScheduleModel(engine: engine))
        _champion = State(initialValue: ChampionModel(engine: engine))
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
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 24) {
                        ScheduleSetupCard(model: model)
                        OneOffCard(model: model)
                        MakeUpCard(model: model)
                        ChampionCard(model: champion)
                    }
                    .frame(width: 380)
                    ScheduleTableCard(model: model)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
        .navigationTitle("Heat Schedule")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("HEAT SCHEDULE")
                .font(CondensedFont.font(size: 48, weight: 800))
            Spacer()
            if let seed = model.seedText {
                Text(seed)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
                    .help("The shuffle seed that built this schedule")
            }
        }
    }
}

struct ScheduleSetupCard: View {
    @Bindable var model: ScheduleModel

    var body: some View {
        RosterCard {
            Text("SCHEDULE SETUP").font(CondensedFont.font(size: 28, weight: 800))
            RosterFieldLabel(label: "Heat grouping") {
                Picker(
                    "Heat grouping",
                    selection: Binding(get: { model.grouping }, set: { model.setGrouping($0) })
                ) {
                    Text("Mix levels, rank by level").tag(Grouping.mixed)
                    Text("Separate levels").tag(Grouping.separate)
                }
                .labelsHidden()
                .frame(minHeight: RosterLayout.minControlHeight)
                .disabled(model.settingsBlocker != nil)
                .help(model.settingsBlocker ?? "How cars are grouped into heats")
            }
            RosterFieldLabel(label: "Lanes on track") {
                Picker(
                    "Lanes on track",
                    selection: Binding(get: { model.laneCount }, set: { model.setLaneCount($0) })
                ) {
                    ForEach(2...4, id: \.self) { Text("\($0) lanes").tag($0) }
                }
                .labelsHidden()
                .frame(minHeight: RosterLayout.minControlHeight)
                .disabled(model.settingsBlocker != nil)
                .help(model.settingsBlocker ?? "How many lanes the track has")
            }
            Divider()
            HStack {
                Text("Total heats").foregroundStyle(Theme.color(.inkMuted))
                Spacer()
                Text("\(model.totalHeats)").font(Theme.font(size: 20, weight: .bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Total heats: \(model.totalHeats)")
            if model.leftOutCount > 0 {
                Text(
                    "\(model.leftOutCount) \(model.leftOutCount == 1 ? "car is" : "cars are") not ready and left out."
                )
                .font(Theme.font(size: 14))
                .foregroundStyle(Theme.color(.chipAttentionText))
            }
            if let overridden = model.overriddenText {
                Text(overridden)
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.chipAttentionText))
                    .accessibilityLabel(overridden)
            }
            Button(model.buildLabel) { model.build() }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(model.buildBlocker != nil)
                .help(
                    model.buildBlocker
                        ?? "Build the heats for the current roster (Shift-Command-B). Heats already raced are kept."
                )
            if let blocker = model.buildBlocker {
                Text(blocker)
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }
}

struct OneOffCard: View {
    @Bindable var model: ScheduleModel

    var body: some View {
        RosterCard {
            Text("ONE-OFF HEAT").font(CondensedFont.font(size: 28, weight: 800))
            let slots = model.oneOffInputs.slots
            ForEach(Array(slots.enumerated()), id: \.offset) { lane, slot in
                LaneField(
                    label: "Lane \(lane + 1) car", slot: slot,
                    text: Binding(
                        get: { model.oneOffText(lane) }, set: { model.setOneOff(lane: lane, text: $0) }),
                    submit: model.addOneOff)
            }
            Toggle("Count toward standings", isOn: $model.oneOffCounts)
                .frame(minHeight: RosterLayout.minControlHeight)
                .help("Off by default: a one-off heat is for fun unless you turn this on")
            Button("Insert as next heat") { model.addOneOff() }
                .buttonStyle(RosterButtonStyle())
                .disabled(model.oneOffBlocker != nil)
                .help(model.oneOffBlocker ?? "Put this heat at the front of the queue")
        }
    }
}

struct LaneField: View {
    let label: String
    let slot: LaneSlot
    @Binding var text: String
    var submit: () -> Void = {}

    var body: some View {
        RosterFieldLabel(label: label) {
            TextField("#", text: $text)
                .font(Theme.font(size: 17))
                .rosterField(invalid: invalid)
                .onSubmit(submit)
                .accessibilityLabel(label)
            if let note {
                Text(note)
                    .font(Theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(invalid ? .red : .inkMuted))
            }
        }
    }

    private var invalid: Bool {
        if case .problem = slot { true } else { false }
    }

    private var note: String? {
        switch slot {
        case .empty: nil
        case .car(_, let name): name
        case .problem(let text): text
        }
    }
}

struct MakeUpCard: View {
    @Bindable var model: ScheduleModel

    var body: some View {
        RosterCard {
            Text("MAKE-UP HEATS").font(CondensedFont.font(size: 28, weight: 800))
            Text("A late arrival or a car that needs a lane gets counting heats at the end.")
                .font(Theme.font(size: 14))
                .foregroundStyle(Theme.color(.inkMuted))
            RosterFieldLabel(label: "Car number") {
                TextField("#", text: $model.makeUpText)
                    .font(Theme.font(size: 17))
                    .rosterField()
                    .onSubmit { model.scheduleMakeUps() }
                    .accessibilityLabel("Car number for make-up heats")
            }
            Button("Add make-up heats") { model.scheduleMakeUps() }
                .buttonStyle(RosterButtonStyle())
                .disabled(model.makeUpBlocker != nil)
                .help(model.makeUpBlocker ?? "Add the heats this car still needs")
        }
    }
}

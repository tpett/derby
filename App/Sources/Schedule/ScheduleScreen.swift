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
        .sheet(
            isPresented: Binding(
                get: { model.buildReview != nil }, set: { if !$0 { model.cancelBuild() } })
        ) {
            if let review = model.buildReview {
                BuildReviewSheet(
                    review: review, confirmLabel: model.buildLabel,
                    confirm: model.continueBuild, cancel: model.cancelBuild)
            }
        }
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
                TargetPicker(
                    title: "Heat grouping",
                    selection: Binding(get: { model.grouping }, set: { model.setGrouping($0) }),
                    options: [
                        TargetOption(Grouping.mixed, "Mix levels, rank by level"),
                        TargetOption(Grouping.separate, "Separate levels"),
                    ]
                )
                .disabled(model.settingsBlocker != nil)
                .help(model.settingsBlocker ?? "How cars are grouped into heats")
            }
            RosterFieldLabel(label: "Lanes on track") {
                TargetPicker(
                    title: "Lanes on track",
                    selection: Binding(get: { model.laneCount }, set: { model.setLaneCount($0) }),
                    options: (2...4).map { TargetOption($0, "\($0) lanes") }
                )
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
            TargetToggle("Count toward standings", isOn: $model.oneOffCounts)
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

struct BuildReviewSheet: View {
    let review: ScheduleModel.BuildReview
    let confirmLabel: String
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("CARS LEFT OUT")
                .font(CondensedFont.font(size: 32, weight: 800))
                .accessibilityAddTraits(.isHeader)
            Text(
                "\(review.leftOut.count) \(review.leftOut.count == 1 ? "car is" : "cars are") not ready and will not race in this schedule."
            )
            .font(Theme.font(size: 16, weight: .semibold))
            if let notice = review.notice {
                Text(notice)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(.red))
                    .accessibilityLabel("Error: \(notice)")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(review.leftOut, id: \.entry) { car in
                        HStack(alignment: .firstTextBaseline) {
                            Text(label(car)).font(Theme.font(size: 15, weight: .bold))
                            Spacer()
                            Text(car.reason)
                                .font(Theme.font(size: 15))
                                .foregroundStyle(Theme.color(.chipAttentionText))
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .frame(maxHeight: 280)
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Leave the schedule as it is (Escape)")
                Button("Continue", action: confirm)
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .help("\(confirmLabel) without these cars (Return)")
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
    }

    private func label(_ car: ScheduleModel.LeftOutCar) -> String {
        let number = car.number.map { "#\($0) " } ?? ""
        return "\(number)\(car.racerName) · \(car.carName)"
    }
}

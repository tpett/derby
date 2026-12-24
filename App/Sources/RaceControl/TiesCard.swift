import DerbyCore
import SwiftUI

struct TiesCard: View {
    let model: RaceControlModel
    @State private var choosing: Set<TieRow.ID> = []

    var body: some View {
        let ties = model.ties
        if !ties.isEmpty {
            RosterCard {
                Text("TIES TO RACE OFF").font(CondensedFont.font(size: 28, weight: 800))
                ForEach(ties) { tie in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(tie.title): tied for place \(tie.place)")
                            .font(Theme.font(size: 16, weight: .bold))
                        Text(tie.cars.joined(separator: ", "))
                            .font(Theme.font(size: 14))
                            .foregroundStyle(Theme.color(.inkMuted))
                        if let status = tie.progress {
                            Text(status).font(Theme.font(size: 14, weight: .semibold))
                        }
                        Button("Build run-off") { model.buildRunOff(tie) }
                            .buttonStyle(RosterButtonStyle(kind: .primary))
                            .disabled(tie.buildBlocker != nil)
                            .help(tie.buildBlocker ?? "Race these cars once to settle the place")
                        judgeChoice(tie)
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }

    @ViewBuilder private func judgeChoice(_ tie: TieRow) -> some View {
        Button(choosing.contains(tie.id) ? "Hide lane choice" : "Race Judge picks lanes…") {
            if choosing.remove(tie.id) == nil { choosing.insert(tie.id) }
        }
        .buttonStyle(RosterButtonStyle())
        .disabled(tie.buildBlocker != nil)
        .help(tie.buildBlocker ?? "Choose each tied car's lane instead of the random draw")
        if tie.buildBlocker == nil, choosing.contains(tie.id) {
            ForEach(tie.tie.entries.indices, id: \.self) { index in
                laneRow(tie, car: tie.tie.entries[index], label: tie.cars[index])
            }
            let blocker = model.judgeLanesBlocker(tie)
            Button("Build run-off with these lanes") { model.buildRunOffWithJudgeLanes(tie) }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .disabled(blocker != nil)
                .help(blocker ?? "Build the run-off with the lanes chosen above; the choice is logged")
            if let blocker {
                Text(blocker)
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.chipAttentionText))
            }
        }
    }

    private func laneRow(_ tie: TieRow, car: EntryID, label: String) -> some View {
        HStack {
            Text(label).font(Theme.font(size: 14))
            Spacer()
            if model.judgeHeatCount(tie) > 1 {
                Picker("Heat", selection: heat(tie, car)) {
                    Text("Heat").tag(0)
                    ForEach(1...model.judgeHeatCount(tie), id: \.self) { Text("Heat \($0)").tag($0) }
                }
                .frame(width: 130)
                .frame(minHeight: 44)
                .help("Heat for \(label)")
                .accessibilityLabel("Heat for \(label)")
            }
            Picker("Lane", selection: lane(tie, car)) {
                Text("Lane").tag(0)
                ForEach(1...model.laneCount, id: \.self) { Text("Lane \($0)").tag($0) }
            }
            .frame(width: 130)
            .frame(minHeight: 44)
            .help("Lane for \(label)")
            .accessibilityLabel("Lane for \(label)")
        }
    }

    private func lane(_ tie: TieRow, _ car: EntryID) -> Binding<Int> {
        Binding(
            get: { model.judgeSlot(tie, car).lane ?? 0 },
            set: { model.setJudgeLane(tie, car, $0 == 0 ? nil : $0) })
    }

    private func heat(_ tie: TieRow, _ car: EntryID) -> Binding<Int> {
        Binding(
            get: { model.judgeSlot(tie, car).heat ?? 0 },
            set: { model.setJudgeHeat(tie, car, $0 == 0 ? nil : $0) })
    }
}

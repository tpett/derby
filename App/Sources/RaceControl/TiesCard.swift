import DerbyCore
import SwiftUI

struct TiesCard: View {
    let model: RaceControlModel
    @State private var choosing: Set<TieRow.ID> = []
    @State private var picks: [EntryID: Int] = [:]

    var body: some View {
        let ties = model.ties
        if !ties.isEmpty {
            RosterCard {
                Text("TIES TO RACE OFF").font(CondensedFont.font(size: 28, weight: 800))
                ForEach(ties) { tie in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(tie.title): tied for place \(tie.place)")
                            .font(.system(size: 16, weight: .bold))
                        Text(tie.cars.joined(separator: ", "))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.color(.inkMuted))
                        if let status = tie.progress {
                            Text(status).font(.system(size: 14, weight: .semibold))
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
        let blocker = tie.buildBlocker ?? model.judgeLanesBlocker(tie)
        Button(choosing.contains(tie.id) ? "Hide lane choice" : "Race Judge picks lanes…") {
            if choosing.remove(tie.id) == nil { choosing.insert(tie.id) }
        }
        .buttonStyle(RosterButtonStyle())
        .disabled(blocker != nil)
        .help(blocker ?? "Choose each tied car's lane instead of the random draw")
        if blocker == nil, choosing.contains(tie.id) {
            ForEach(Array(zip(tie.tie.entries, tie.cars)), id: \.0) { car, label in
                Picker(label, selection: lane(of: car)) {
                    Text("Choose a lane").tag(0)
                    ForEach(1...model.laneCount, id: \.self) { Text("Lane \($0)").tag($0) }
                }
                .frame(minHeight: 44)
                .help("Lane for \(label)")
                .accessibilityLabel("Lane for \(label)")
            }
            Button("Build run-off with these lanes") { model.buildRunOff(tie, judgeLanes: picks) }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .help("Build the run-off with the lanes chosen above; the choice is logged")
        }
    }

    private func lane(of car: EntryID) -> Binding<Int> {
        Binding(
            get: { picks[car] ?? 0 },
            set: { picks[car] = $0 == 0 ? nil : $0 })
    }
}

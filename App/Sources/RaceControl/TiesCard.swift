import SwiftUI

struct TiesCard: View {
    let model: RaceControlModel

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
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }
}

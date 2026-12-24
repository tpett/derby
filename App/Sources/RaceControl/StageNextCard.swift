import SwiftUI

struct StageNextCard: View {
    let model: RaceControlModel

    var body: some View {
        RosterCard {
            Text("UP NEXT").font(CondensedFont.font(size: 28, weight: 800))
            if let next = model.next {
                Text(model.name(of: next).text)
                    .font(Theme.font(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(model.nextLanes) { lane in
                HStack(spacing: 8) {
                    Text("\(lane.lane)")
                        .font(Theme.font(size: 16, weight: .bold))
                        .frame(width: 20, alignment: .leading)
                    switch lane.occupant {
                    case .car(let number, let racer):
                        Text(racer).font(Theme.font(size: 16)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(number).font(Theme.font(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.color(.inkMuted))
                    case .empty:
                        Text("Empty lane").foregroundStyle(Theme.color(.inkMuted))
                    case .absent(let reason):
                        Text(reason).foregroundStyle(Theme.color(.chipFailedText))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            CommandButton(model: model, command: .stageNext)
            if let blocker = model.stageBlocker {
                Text(blocker).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }
}

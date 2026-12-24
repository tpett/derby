import SwiftUI

struct StageNextCard: View {
    let model: RaceControlModel

    var body: some View {
        RosterCard {
            Text("UP NEXT").font(CondensedFont.font(size: 28, weight: 800))
            if let next = model.next {
                Text(model.name(of: next).text)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            Button(model.stageLabel) { Task { await model.stageNext() } }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model.stageBlocker != nil || model.isBusy)
                .help(model.stageBlocker ?? "Place the next heat on the track (Command-N)")
            if let blocker = model.stageBlocker {
                Text(blocker).font(.system(size: 14)).foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }
}

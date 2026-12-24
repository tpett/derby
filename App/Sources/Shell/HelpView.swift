import SwiftUI

struct HelpView: View {
    static let windowID = "help"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("DERBY HELP")
                    .font(CondensedFont.font(size: 40))
                ForEach(HelpContent.topics, id: \.title) { topic in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(topic.title)
                            .font(Theme.font(size: 20, weight: .bold))
                        ForEach(Array(topic.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(index + 1).")
                                    .font(Theme.font(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.color(.inkMuted))
                                    .frame(width: 24, alignment: .trailing)
                                Text(step)
                                    .font(Theme.font(size: 15))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.color(.ink))
        .background(Theme.color(.paper))
        .frame(minWidth: 560, minHeight: 480)
    }
}

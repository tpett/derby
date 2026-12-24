import SwiftUI

struct ProjectorWarningCard: View {
    let warning: ProjectorWarning
    var action: ProjectorWarningAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(warning.title.uppercased())
                .font(CondensedFont.font(size: 28, weight: 700))
            Text(warning.message)
                .font(Theme.font(size: 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action.title) { action.perform() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
            }
        }
        .foregroundStyle(Theme.color(.chipAttentionText))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.color(.chipAttentionBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.color(.bannerBorder), lineWidth: 3))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Projector warning: \(warning.title). \(warning.message)")
    }
}

import SwiftUI

struct ProjectorWarningCard: View {
    let warning: ProjectorWarning

    var body: some View {
        Text(warning.message)
            .font(Theme.font(size: 16, weight: .semibold))
            .foregroundStyle(Theme.color(.chipAttentionText))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.color(.chipAttentionBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.color(.bannerBorder), lineWidth: 2))
            .accessibilityLabel("Projector warning: \(warning.message)")
    }
}

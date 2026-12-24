import SwiftUI

struct InterruptedHeatCard: View {
    let notice: InterruptedHeatNotice
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(notice.title).font(Theme.font(size: 20, weight: .bold))
            Text(notice.detail).font(Theme.font(size: 16)).fixedSize(horizontal: false, vertical: true)
            Button("Dismiss", action: dismiss)
                .buttonStyle(RosterButtonStyle())
                .help("Hide this notice")
        }
        .foregroundStyle(Theme.color(.chipAttentionText))
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(.chipAttentionBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notice: \(notice.title)")
    }
}

import SwiftUI

struct EventSidebarHeader: View {
    let branding: EventBranding

    var body: some View {
        HStack(spacing: 8) {
            if let logoURL = branding.logoURL {
                AsyncImage(url: logoURL) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: 44, maxHeight: 44)
                .accessibilityHidden(true)
            }
            Text(branding.sidebarTitle ?? EventBranding.windowTitleWithoutEvent.uppercased())
                .font(.custom(Theme.fontFamily, size: 18).weight(.bold))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

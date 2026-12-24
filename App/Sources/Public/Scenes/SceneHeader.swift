import AppKit
import SwiftUI

struct PublicSceneHeader<Trailing: View>: View {
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let trailingWidth: Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        let logoSize = logo.flatMap {
            SceneHeaderLayout.logoSize(pixelWidth: $0.pixelSize.width, pixelHeight: $0.pixelSize.height)
        }
        let upper = title.uppercased()
        let fit = PublicFit.headerTitle(
            baseSize: SceneHeaderLayout.titleSize,
            naturalWidth: CondensedFont.measuredWidth(
                of: upper, size: CGFloat(SceneHeaderLayout.titleSize), weight: 800),
            boxWidth: SceneHeaderLayout.titleBoxWidth(logo: logoSize, trailingWidth: trailingWidth))
        HStack(spacing: 0) {
            HStack(spacing: CGFloat(SceneHeaderLayout.logoGap)) {
                if let logo, let logoSize {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: CGFloat(logoSize.width), height: CGFloat(logoSize.height))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(upper)
                        .font(CondensedFont.font(size: CGFloat(fit.size)))
                        .tracking(CGFloat(fit.size) * 0.03)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let troop = SceneHeaderLayout.troopText(troopLine) {
                        Text(troop.uppercased())
                            .font(SceneText.label(SceneHeaderLayout.troopSize))
                            .tracking(CGFloat(SceneHeaderLayout.troopSize) * 0.14)
                            .foregroundStyle(Theme.color(.tan))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: CGFloat(SceneHeaderLayout.minimumGap))
            trailing
        }
        .padding(.horizontal, CGFloat(SceneHeaderLayout.horizontalPadding))
        .frame(height: CGFloat(SceneHeaderLayout.height))
        .background(Theme.color(.navy))
        .overlay(alignment: .bottom) { Theme.color(.orange).frame(height: 4) }
        .foregroundStyle(Theme.color(.cream))
    }
}

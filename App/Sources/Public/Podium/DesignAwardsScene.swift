import AppKit
import DerbyCore
import SwiftUI

struct DesignAwardsScene: View {
    let group: DesignAwardGroup
    let carsByEntry: [EntryID: PodiumCar]
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let showPhotos: Bool
    let photos: any PhotoProvider
    let onKey: (DesignAwardsPager.Key) -> Void

    var body: some View {
        let shown = PhotoAvailability.shown(
            entries: group.awards.map(\.winner), showPhotos: showPhotos, provider: photos)
        let cards = DesignAwardsLayout.cards(group.awards, photos: shown)
        let qualifier = group.label.uppercased()
        let headingWidth =
            SceneText.labelWidth(qualifier, size: 30, tracking: 4) + 20
            + CondensedFont.measuredWidth(of: "DESIGN AWARDS", size: 88)
        VStack(spacing: 0) {
            PublicSceneHeader(title: title, troopLine: troopLine, logo: logo, trailingWidth: headingWidth) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text(qualifier)
                        .font(.custom(Theme.fontFamily, size: 30).weight(.semibold))
                        .tracking(4)
                        .foregroundStyle(Theme.color(.tan))
                        .lineLimit(1)
                    Text("DESIGN AWARDS")
                        .font(CondensedFont.font(size: 88))
                        .foregroundStyle(Theme.color(.orange))
                }
                .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: CGFloat(DesignAwardsLayout.gridSpacing)) {
                ForEach(Array(stride(from: 0, to: cards.count, by: DesignAwardsLayout.columns)), id: \.self) { start in
                    HStack(alignment: .top, spacing: CGFloat(DesignAwardsLayout.gridSpacing)) {
                        ForEach(start..<min(start + DesignAwardsLayout.columns, cards.count), id: \.self) { index in
                            AwardCard(
                                title: group.awards[index].title, layout: cards[index],
                                car: carsByEntry[group.awards[index].winner], photos: photos)
                        }
                    }
                }
            }
            .padding(.horizontal, CGFloat(DesignAwardsLayout.sideMargin))
            .padding(.vertical, CGFloat(DesignAwardsLayout.verticalPadding))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
        .focusable()
        .onKeyPress(.space) {
            onKey(.space)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            onKey(.leftArrow)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            onKey(.rightArrow)
            return .handled
        }
        .onKeyPress(.upArrow) {
            onKey(.upArrow)
            return .handled
        }
        .onKeyPress(.downArrow) {
            onKey(.downArrow)
            return .handled
        }
    }
}

private struct AwardCard: View {
    let title: String
    let layout: AwardCardLayout
    let car: PodiumCar?
    let photos: any PhotoProvider

    var body: some View {
        HStack(alignment: .center, spacing: CGFloat(DesignAwardsLayout.photoGap)) {
            if let photo = layout.photo {
                PhotoTile(image: photos.photoImage(for: layout.winner), size: photo)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title.uppercased())
                    .font(CondensedFont.font(size: 40))
                    .tracking(1.2)
                    .foregroundStyle(Theme.color(.orange))
                if let car {
                    let fit = PublicFit.name(
                        baseSize: NameSize.designAwards,
                        naturalWidth: CondensedFont.measuredWidth(
                            of: car.racerName, size: CGFloat(NameSize.designAwards), weight: 700),
                        boxWidth: layout.textWidth)
                    Text(car.racerName)
                        .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                        .lineLimit(1)
                    Text(car.caption)
                        .font(.custom(Theme.fontFamily, size: CGFloat(DesignAwardsLayout.captionSize)))
                        .foregroundStyle(Theme.color(.tan))
                        .lineLimit(1)
                }
            }
            .frame(width: CGFloat(layout.textWidth), alignment: .leading)
        }
        .padding(CGFloat(DesignAwardsLayout.cardPadding))
        .frame(width: CGFloat(DesignAwardsLayout.cardWidth), height: CGFloat(layout.height), alignment: .leading)
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 16))
    }
}

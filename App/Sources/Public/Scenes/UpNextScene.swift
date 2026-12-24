import AppKit
import DerbyCore
import SwiftUI

struct UpNextScene: View {
    let model: UpNextModel
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let photos: any PhotoProvider

    var body: some View {
        VStack(spacing: 0) {
            PublicSceneHeader(
                title: title, troopLine: troopLine, logo: logo,
                trailingWidth: CondensedFont.measuredWidth(of: "UP NEXT", size: 88)
            ) {
                Text("UP NEXT")
                    .font(CondensedFont.font(size: 88))
                    .foregroundStyle(Theme.color(.orange))
            }
            if let heatTitle = model.heatTitle {
                HStack(alignment: .top, spacing: CGFloat(UpNextLayout.columnGap)) {
                    cards(heatTitle: heatTitle)
                    coming
                }
                .padding(.horizontal, 64)
                .padding(.vertical, 40)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Text(UpNextModel.finishedText.uppercased())
                    .font(CondensedFont.font(size: 120))
                    .foregroundStyle(Theme.color(.cream))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Up next, \(model.heatTitle ?? UpNextModel.finishedText)")
    }

    private func cards(heatTitle: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat(UpNextLayout.headingGap)) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(heatTitle.uppercased())
                    .font(CondensedFont.font(size: CGFloat(UpNextLayout.headingTitleSize)))
                    .tracking(CGFloat(UpNextLayout.headingTitleSize) * 0.04)
                    .lineLimit(1)
                Text("RACERS TO STAGING")
                    .font(SceneText.label(UpNextLayout.headingSubtitleSize))
                    .tracking(CGFloat(UpNextLayout.headingSubtitleSize) * 0.12)
                    .foregroundStyle(Theme.color(.tan))
            }
            .frame(height: CGFloat(UpNextLayout.headingHeight), alignment: .leading)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(
                        .fixed(CGFloat(UpNextLayout.cardWidth)), spacing: CGFloat(UpNextLayout.gridSpacing)),
                    count: UpNextLayout.columns),
                alignment: .leading, spacing: CGFloat(UpNextLayout.gridSpacing)
            ) {
                ForEach(model.cards, id: \.lane) { card in
                    UpNextCard(card: card, photos: photos)
                }
            }
        }
        .frame(width: CGFloat(UpNextLayout.leftWidth), alignment: .topLeading)
    }

    private var coming: some View {
        VStack(alignment: .leading, spacing: CGFloat(UpNextLayout.comingSpacing)) {
            Text("COMING UP · CAR NUMBERS")
                .font(SceneText.label(UpNextLayout.comingHeadingSize))
                .tracking(CGFloat(UpNextLayout.comingHeadingSize) * 0.14)
                .foregroundStyle(Theme.color(.tan))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: CGFloat(UpNextLayout.comingHeadingHeight), alignment: .leading)
            ForEach(Array(model.coming.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.title.uppercased())
                        .font(CondensedFont.font(size: CGFloat(UpNextLayout.comingTitleSize)))
                        .tracking(CGFloat(UpNextLayout.comingTitleSize) * 0.04)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Spacer(minLength: 8)
                    HStack(spacing: 10) {
                        ForEach(Array(row.carNumbers.enumerated()), id: \.offset) { _, number in
                            Text(number)
                                .font(CondensedFont.font(size: CGFloat(UpNextLayout.comingNumberSize), weight: 700))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.color(.navyDeep), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(.horizontal, 28)
                .frame(height: CGFloat(UpNextLayout.comingRowHeight))
                .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .frame(width: CGFloat(UpNextLayout.rightWidth), alignment: .topLeading)
    }
}

private struct UpNextCard: View {
    let card: UpNextModel.Card
    let photos: any PhotoProvider

    var body: some View {
        VStack(spacing: 0) {
            if card.showsPhoto, let entry = card.entry {
                FilledPhoto(image: photos.photoImage(for: entry))
                    .frame(width: CGFloat(UpNextLayout.photoWidth), height: CGFloat(UpNextLayout.photoHeight))
                    .clipped()
                UpNextCardInfo(card: card)
            } else {
                UpNextCardInfo(card: card).frame(maxHeight: .infinity)
            }
        }
        .frame(width: CGFloat(UpNextLayout.cardWidth), height: CGFloat(UpNextLayout.cardHeight), alignment: .top)
        .background(Theme.color(.navy))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .opacity(card.isEmpty ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }
}

struct UpNextCardInfo: View {
    let card: UpNextModel.Card

    private var laneBadge: some View {
        Text("\(card.lane)")
            .font(CondensedFont.font(size: CGFloat(UpNextLayout.laneNumberSize)))
            .foregroundStyle(Theme.color(.navyDeep))
            .frame(width: CGFloat(UpNextLayout.laneCircle), height: CGFloat(UpNextLayout.laneCircle))
            .background(Theme.color(SceneLane.color(forLane: card.lane)), in: Circle())
            .accessibilityLabel("Lane \(card.lane)")
    }

    var body: some View {
        if !card.showsPhoto, let racer = card.racerName {
            photoFree(racer: racer)
        } else {
            standard
        }
    }

    private var standard: some View {
        HStack(spacing: CGFloat(UpNextLayout.cardGap)) {
            laneBadge
            if let racer = card.racerName {
                occupied(racer: racer)
            } else {
                Text("Empty lane")
                    .font(SceneText.label(UpNextLayout.carNameSize, weight: .regular))
                    .foregroundStyle(Theme.color(.tan))
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, CGFloat(UpNextLayout.cardPadding))
        .padding(.vertical, 20)
    }

    private func photoFree(racer: String) -> some View {
        let fit = PublicFit.name(
            baseSize: UpNextLayout.nameSize,
            naturalWidth: CondensedFont.measuredWidth(
                of: racer, size: CGFloat(UpNextLayout.nameSize), weight: 700),
            boxWidth: UpNextLayout.photoFreeNameBoxWidth)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                laneBadge
                Spacer(minLength: CGFloat(UpNextLayout.cardGap))
                if let number = card.carNumberText {
                    Text(number)
                        .font(CondensedFont.font(size: CGFloat(UpNextLayout.numberSize)))
                        .foregroundStyle(Theme.color(.tan))
                        .fixedSize()
                }
            }
            Text(racer)
                .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                .lineLimit(fit.truncates ? UpNextLayout.photoFreeNameLines : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
            if let car = card.carName {
                Text(car)
                    .font(.custom(Theme.fontFamily, size: CGFloat(UpNextLayout.carNameSize)))
                    .foregroundStyle(Theme.color(.tan))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, CGFloat(UpNextLayout.cardPadding))
        .padding(.vertical, 20)
    }

    private func occupied(racer: String) -> some View {
        let numberWidth =
            card.carNumberText.map {
                CondensedFont.measuredWidth(of: $0, size: CGFloat(UpNextLayout.numberSize))
            } ?? 0
        let fit = PublicFit.name(
            baseSize: UpNextLayout.nameSize,
            naturalWidth: CondensedFont.measuredWidth(
                of: racer, size: CGFloat(UpNextLayout.nameSize), weight: 700),
            boxWidth: UpNextLayout.nameBoxWidth(numberWidth: numberWidth))
        return HStack(spacing: CGFloat(UpNextLayout.cardGap)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(racer)
                    .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: CGFloat(fit.size), alignment: .center)
                if let car = card.carName {
                    Text(car)
                        .font(.custom(Theme.fontFamily, size: CGFloat(UpNextLayout.carNameSize)))
                        .foregroundStyle(Theme.color(.tan))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(height: CGFloat(UpNextLayout.carLineHeight), alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let number = card.carNumberText {
                Text(number)
                    .font(CondensedFont.font(size: CGFloat(UpNextLayout.numberSize)))
                    .foregroundStyle(Theme.color(.tan))
                    .fixedSize()
                    .frame(height: CGFloat(UpNextLayout.numberSize))
            }
        }
    }
}

private struct FilledPhoto: View {
    let image: NSImage?

    var body: some View {
        if let image {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            Theme.color(.photoA)
        }
    }
}

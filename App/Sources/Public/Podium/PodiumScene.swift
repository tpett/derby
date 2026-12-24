import AppKit
import DerbyCore
import SwiftUI

struct PodiumScene: View {
    let heading: PodiumHeading
    let steps: [PodiumStep]
    let reveal: PodiumReveal
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let showPhotos: Bool
    let photos: any PhotoProvider

    var body: some View {
        let shown = PhotoAvailability.shown(
            entries: steps.flatMap { $0.cars.map(\.entry) }, showPhotos: showPhotos, provider: photos)
        let layout = PodiumLayout.steps(steps, photos: shown)
        let cars = Dictionary(steps.flatMap { $0.cars }.map { ($0.entry, $0) }, uniquingKeysWith: { first, _ in first })
        let headingWidth =
            SceneText.labelWidth(heading.qualifier.uppercased(), size: 30, tracking: 4) + 20
            + CondensedFont.measuredWidth(of: "CHAMPIONS", size: 88)
        VStack(spacing: 0) {
            PublicSceneHeader(title: title, troopLine: troopLine, logo: logo, trailingWidth: headingWidth) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text(heading.qualifier.uppercased())
                        .font(.custom(Theme.fontFamily, size: 30).weight(.semibold))
                        .tracking(4)
                        .foregroundStyle(Theme.color(.tan))
                    Text("CHAMPIONS")
                        .font(CondensedFont.font(size: 88))
                        .foregroundStyle(Theme.color(.orange))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(heading.text)
            }
            HStack(alignment: .bottom, spacing: CGFloat(PodiumLayout.gap)) {
                ForEach(layout, id: \.place) { step in
                    PodiumColumn(
                        step: step, cars: cars, isRevealed: reveal.visiblePlaces.contains(step.place),
                        photos: photos)
                }
            }
            .padding(.top, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
    }
}

private struct PodiumColumn: View {
    let step: PodiumStepLayout
    let cars: [EntryID: PodiumCar]
    let isRevealed: Bool
    let photos: any PhotoProvider

    private var fill: Color {
        switch step.place {
        case 1: Theme.color(.gold)
        case 2: Theme.color(.silver)
        case 3: Theme.color(.bronze)
        default: Theme.color(.fourth)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(step.cars, id: \.entry) { slot in
                    if let car = cars[slot.entry] {
                        PodiumCarLabel(car: car, slot: slot, place: step.place, photos: photos)
                    }
                }
            }
            .opacity(isRevealed ? 1 : 0)
            .accessibilityHidden(!isRevealed)
            Text("\(step.place)")
                .font(CondensedFont.font(size: step.place == 1 ? 280 : 200))
                .foregroundStyle(Theme.color(.navyDeep))
                .padding(.top, 18)
                .frame(maxWidth: .infinity, minHeight: CGFloat(step.pedestalHeight), alignment: .top)
                .background(fill, in: UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
                .opacity(isRevealed ? 1 : 0.25)
        }
        .frame(width: CGFloat(step.width))
    }
}

private struct PodiumCarLabel: View {
    let car: PodiumCar
    let slot: PodiumCarLayout
    let place: Int
    let photos: any PhotoProvider

    var body: some View {
        let base = PodiumLayout.nameSize(place: place)
        let fit = PublicFit.name(
            baseSize: base,
            naturalWidth: CondensedFont.measuredWidth(of: car.racerName, size: CGFloat(base), weight: 700),
            boxWidth: PodiumLayout.nameBox(slotWidth: slot.slotWidth))
        VStack(spacing: 6) {
            if let photo = slot.photo {
                PhotoTile(data: photos.photoData(for: car.entry), size: photo)
                    .padding(.bottom, CGFloat(PodiumLayout.photoGap - 6))
            }
            Text(car.racerName)
                .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                .lineLimit(1)
                .truncationMode(.tail)
            Text(car.caption)
                .font(.custom(Theme.fontFamily, size: CGFloat(PodiumLayout.captionSize)))
                .foregroundStyle(Theme.color(.tan))
                .lineLimit(1)
            if let average = car.averageText {
                Text("\(average) avg")
                    .font(CondensedFont.font(size: CGFloat(PodiumLayout.averageSize), weight: 700))
                    .foregroundStyle(place == 1 ? Theme.color(.gold) : Theme.color(.silver))
            }
        }
        .padding(.bottom, 28)
        .frame(width: CGFloat(slot.slotWidth))
        .multilineTextAlignment(.center)
    }
}

struct PhotoTile: View {
    let data: Data?
    let size: PhotoSize

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Theme.color(.photoA)
            }
        }
        .frame(width: CGFloat(size.width), height: CGFloat(size.height))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.color(.navyLine), lineWidth: 2))
    }
}

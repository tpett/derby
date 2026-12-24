import SwiftUI

struct PodiumScene: View {
    let qualifier: String
    let steps: [PodiumStep]
    let reveal: PodiumReveal

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(qualifier.uppercased())
                    .font(.custom(Theme.fontFamily, size: 30).weight(.semibold))
                    .tracking(4)
                    .foregroundStyle(Theme.color(.tan))
                Text("CHAMPIONS")
                    .font(CondensedFont.font(size: 88))
                    .foregroundStyle(Theme.color(.orange))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 64)
            .frame(height: 128)
            HStack(alignment: .bottom, spacing: 32) {
                ForEach(PodiumLayout.displayOrder(steps), id: \.place) { step in
                    PodiumColumn(step: step, isRevealed: reveal.visiblePlaces.contains(step.place))
                }
            }
            .padding(.horizontal, 96)
            .padding(.top, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
    }
}

private struct PodiumColumn: View {
    let step: PodiumStep
    let isRevealed: Bool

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
            VStack(spacing: 6) {
                ForEach(step.cars, id: \.entry) { car in
                    PodiumCarLabel(car: car, place: step.place)
                }
            }
            .padding(.bottom, 28)
            .opacity(isRevealed ? 1 : 0)
            Text("\(step.place)")
                .font(CondensedFont.font(size: step.place == 1 ? 280 : 200))
                .foregroundStyle(Theme.color(.navyDeep))
                .padding(.top, 18)
                .frame(
                    maxWidth: .infinity, minHeight: CGFloat(PodiumLayout.pedestalHeight(step.place)),
                    alignment: .top
                )
                .background(fill, in: UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
                .opacity(isRevealed ? 1 : 0.25)
        }
        .frame(width: step.place == 1 ? 580 : 520)
        .animation(nil, value: isRevealed)
    }
}

private struct PodiumCarLabel: View {
    let car: PodiumCar
    let place: Int

    var body: some View {
        let base = PodiumLayout.nameSize(place: place)
        let fit = PublicFit.name(
            baseSize: base,
            naturalWidth: CondensedFont.measuredWidth(of: car.racerName, size: CGFloat(base), weight: 700),
            boxWidth: place == 1 ? 580 : 520)
        VStack(spacing: 6) {
            Text(car.racerName)
                .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                .lineLimit(1)
                .truncationMode(.tail)
            Text(car.caption)
                .font(.custom(Theme.fontFamily, size: CGFloat(PublicFit.label(requestedSize: 30))))
                .foregroundStyle(Theme.color(.tan))
                .lineLimit(1)
            if let average = car.averageText {
                Text("\(average) avg")
                    .font(CondensedFont.font(size: place == 1 ? 60 : 52, weight: 700))
                    .foregroundStyle(place == 1 ? Theme.color(.gold) : Theme.color(.silver))
            }
        }
        .multilineTextAlignment(.center)
    }
}

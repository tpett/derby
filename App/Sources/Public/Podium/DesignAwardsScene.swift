import DerbyCore
import SwiftUI

struct DesignAwardsScene: View {
    let group: DesignAwardGroup
    let carsByEntry: [EntryID: PodiumCar]
    let onKey: (DesignAwardsPager.Key) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(group.label.uppercased())
                .font(CondensedFont.font(size: 88))
                .foregroundStyle(Theme.color(.orange))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 32), GridItem(.flexible())], spacing: 32) {
                ForEach(group.awards, id: \.title) { award in
                    AwardCard(title: award.title, car: carsByEntry[award.winner])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 96)
        .padding(.vertical, 40)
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
    let car: PodiumCar?

    var body: some View {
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
                    boxWidth: 700)
                Text(car.racerName)
                    .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                    .lineLimit(1)
                Text(car.caption)
                    .font(.custom(Theme.fontFamily, size: CGFloat(PublicFit.label(requestedSize: 30))))
                    .foregroundStyle(Theme.color(.tan))
                    .lineLimit(1)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 16))
    }
}

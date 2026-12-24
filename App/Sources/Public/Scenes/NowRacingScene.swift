import DerbyCore
import SwiftUI

struct NowRacingScene: View {
    let model: NowRacingModel
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let photos: any PhotoProvider

    var body: some View {
        let headingWidth =
            SceneText.labelWidth("NOW RACING", size: 30, tracking: 4.2)
            + CondensedFont.measuredWidth(of: model.heatName.title.uppercased(), size: 88)
            + (model.heatName.total.map { SceneText.labelWidth($0, size: 30, weight: 500) } ?? 0) + 40
        VStack(spacing: 0) {
            PublicSceneHeader(
                title: title, troopLine: troopLine, logo: logo, trailingWidth: headingWidth
            ) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text("NOW RACING")
                        .font(SceneText.label(30))
                        .tracking(4.2)
                        .foregroundStyle(Theme.color(.tan))
                    Text(model.heatName.title.uppercased())
                        .font(CondensedFont.font(size: 88))
                        .foregroundStyle(Theme.color(.orange))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let total = model.heatName.total {
                        Text(total)
                            .font(SceneText.label(30, weight: .medium))
                            .foregroundStyle(Theme.color(.tan))
                    }
                }
            }
            VStack(spacing: CGFloat(NowRacingLayout.rowSpacing)) {
                ForEach(model.lanes, id: \.lane) { lane in
                    NowRacingRow(lane: lane, photos: photos)
                }
            }
            .padding(.horizontal, 64)
            .padding(.top, CGFloat(NowRacingLayout.bodyTopPadding))
            .padding(.bottom, CGFloat(NowRacingLayout.bodyBottomPadding))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            NowRacingStrip(upcoming: model.upcoming)
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now racing, \(model.heatName.text)")
    }
}

private struct NowRacingRow: View {
    let lane: NowRacingModel.Lane
    let photos: any PhotoProvider

    var body: some View {
        HStack(spacing: 0) {
            Text("\(lane.lane)")
                .font(CondensedFont.font(size: CGFloat(NowRacingLayout.laneNumberSize)))
                .foregroundStyle(Theme.color(.navyDeep))
                .frame(width: CGFloat(NowRacingLayout.laneTabWidth), height: CGFloat(NowRacingLayout.rowHeight))
                .background(Theme.color(SceneLane.color(forLane: lane.lane)))
                .accessibilityLabel("Lane \(lane.lane)")
            if let racer = lane.racerName {
                occupied(racer: racer)
            } else {
                Text(lane.emptyText)
                    .font(SceneText.label(NowRacingLayout.detailSize))
                    .foregroundStyle(Theme.color(.tan))
                    .padding(.horizontal, CGFloat(NowRacingLayout.rowPadding))
                Spacer(minLength: 0)
            }
        }
        .frame(height: CGFloat(NowRacingLayout.rowHeight))
        .background(Theme.color(.navy))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .opacity(lane.isEmpty ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }

    private func occupied(racer: String) -> some View {
        let box = NowRacingLayout.nameBoxWidth(hasPhoto: lane.showsPhoto, hasChip: lane.chip != nil)
        let fit = PublicFit.name(
            baseSize: NameSize.nowRacing,
            naturalWidth: CondensedFont.measuredWidth(
                of: racer, size: CGFloat(NameSize.nowRacing), weight: 700),
            boxWidth: box)
        return HStack(spacing: CGFloat(NowRacingLayout.gap)) {
            VStack(spacing: 0) {
                Text("CAR")
                    .font(SceneText.label(NowRacingLayout.carLabelSize))
                    .tracking(CGFloat(NowRacingLayout.carLabelSize) * 0.16)
                    .foregroundStyle(Theme.color(.tan))
                Text(lane.carNumber ?? "–")
                    .font(CondensedFont.font(size: CGFloat(NowRacingLayout.carNumberSize)))
            }
            .padding(.vertical, 8)
            .frame(width: CGFloat(NowRacingLayout.carBoxWidth))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.color(.navyLine), lineWidth: 3))
            if lane.showsPhoto, let entry = lane.entry {
                PhotoTile(
                    data: photos.photoData(for: entry), size: PhotoSize(fittingWidth: NowRacingLayout.photoWidth))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(racer)
                    .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(lane.detail)
                    .font(.custom(Theme.fontFamily, size: CGFloat(NowRacingLayout.detailSize)))
                    .foregroundStyle(Theme.color(.tan))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let chip = lane.chip {
                NowRacingChipView(chip: chip)
            }
        }
        .padding(.horizontal, CGFloat(NowRacingLayout.rowPadding))
    }
}

private struct NowRacingChipView: View {
    let chip: NowRacingModel.Chip

    private var color: Color {
        switch chip {
        case .staged: Theme.color(.greenBright)
        case .ready: Theme.color(.orange)
        case .racing: Theme.color(.orange)
        case .finished: Theme.color(.tan)
        }
    }

    var body: some View {
        Text(chip.label)
            .font(SceneText.label(NowRacingLayout.chipSize, weight: .bold))
            .tracking(CGFloat(NowRacingLayout.chipSize) * 0.16)
            .foregroundStyle(chip == .racing ? Theme.color(.navyDeep) : color)
            .frame(width: CGFloat(NowRacingLayout.chipWidth))
            .padding(.vertical, 10)
            .background(chip == .racing ? color : .clear, in: Capsule())
            .overlay(Capsule().stroke(color, lineWidth: 3))
    }
}

private struct NowRacingStrip: View {
    let upcoming: NowRacingModel.Upcoming

    var body: some View {
        HStack(spacing: 40) {
            switch upcoming {
            case .lastHeat:
                Text(NowRacingModel.lastHeatText.uppercased())
                    .font(CondensedFont.font(size: CGFloat(NowRacingLayout.stripTitleSize)))
                    .tracking(CGFloat(NowRacingLayout.stripTitleSize) * 0.08)
                    .foregroundStyle(Theme.color(.orange))
            case .heat(let name, let racers):
                Text("UP NEXT · \(name.uppercased())")
                    .font(CondensedFont.font(size: CGFloat(NowRacingLayout.stripTitleSize)))
                    .tracking(CGFloat(NowRacingLayout.stripTitleSize) * 0.08)
                    .foregroundStyle(Theme.color(.orange))
                    .lineLimit(1)
                    .fixedSize()
                HStack(spacing: 44) {
                    ForEach(Array(racers.enumerated()), id: \.offset) { _, racer in
                        HStack(spacing: 8) {
                            Text(racer.name).lineLimit(1).truncationMode(.tail)
                            if let number = racer.carNumber {
                                Text("#\(number)").foregroundStyle(Theme.color(.tan))
                            }
                        }
                    }
                }
                .font(SceneText.label(NowRacingLayout.stripSize, weight: .medium))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 64)
        .frame(height: CGFloat(NowRacingLayout.stripHeight))
        .frame(maxWidth: .infinity)
        .background(Theme.color(.navyDarkest))
    }
}

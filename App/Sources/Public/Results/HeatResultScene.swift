import AppKit
import DerbyCore
import SwiftUI

struct HeatResultScene: View {
    let model: HeatResultModel
    let title: String
    let troopLine: String?
    let logo: NSImage?
    let showPhotos: Bool
    let photos: any PhotoProvider

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: CGFloat(HeatResultLayout.rowGap)) {
                ForEach(model.rows, id: \.lane) { row in
                    HeatResultRowView(row: row, photoData: photoData(for: row), timeColumnWidth: timeColumnWidth)
                }
            }
            .padding(.top, CGFloat(HeatResultLayout.topPadding))
            .padding(.horizontal, 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
    }

    private var header: some View {
        let text = model.title.uppercased()
        let size = HeatResultLayout.titleSize
        let fit = PublicFit.headerTitle(
            baseSize: size,
            naturalWidth: CondensedFont.measuredWidth(of: text, size: CGFloat(size)),
            boxWidth: HeatResultLayout.titleBoxWidth)
        let trailingWidth =
            SceneText.labelWidth("FINAL", size: 30, tracking: 4) + 20
            + CondensedFont.measuredWidth(of: text, size: CGFloat(fit.size))
        return PublicSceneHeader(title: title, troopLine: troopLine, logo: logo, trailingWidth: trailingWidth) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text("FINAL")
                    .font(.custom(Theme.fontFamily, size: 30).weight(.semibold))
                    .tracking(4)
                    .foregroundStyle(Theme.color(.tan))
                Text(text)
                    .font(CondensedFont.font(size: CGFloat(fit.size)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(Theme.color(.orange))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private var timeColumnWidth: Int {
        let time = model.rows.map {
            CondensedFont.measuredWidth(of: $0.timeText, size: CGFloat(HeatResultLayout.timeSize))
        }
        return time.max() ?? 0
    }

    private func photoData(for row: HeatResultRow) -> Data? {
        guard PublicFit.showsPhotoTile(photosEnabled: showPhotos, hasPhoto: photos.hasPhoto(for: row.car.entry))
        else { return nil }
        return photos.photoData(for: row.car.entry)
    }
}

private struct HeatResultRowView: View {
    let row: HeatResultRow
    let photoData: Data?
    let timeColumnWidth: Int

    private var placeFill: Color {
        switch row.place {
        case 1: Theme.color(.gold)
        case 2: Theme.color(.silver)
        case 3: Theme.color(.bronze)
        case .some: Theme.color(.fourth)
        case nil: Theme.color(.navyLine)
        }
    }

    private var laneFill: Color {
        switch row.lane {
        case 1: Theme.color(.orange)
        case 2: Theme.color(.sky)
        case 3: Theme.color(.tan)
        default: Theme.color(.green)
        }
    }

    var body: some View {
        let hasPhoto = photoData != nil
        let columnWidth = max(timeColumnWidth, labelWidth)
        let box = HeatResultLayout.nameBoxWidth(showsPhoto: hasPhoto, timeColumnWidth: columnWidth)
        let base = NameSize.heatResult
        let fit = HeatResultLayout.nameFit(
            naturalWidth: CondensedFont.measuredWidth(of: row.car.racerName, size: CGFloat(base), weight: 700),
            boxWidth: box)
        HStack(spacing: 0) {
            placeBlock
            HStack(spacing: CGFloat(HeatResultLayout.itemGap)) {
                Text("\(row.lane)")
                    .font(CondensedFont.font(size: CGFloat(HeatResultLayout.laneSize)))
                    .foregroundStyle(Theme.color(.navyDeep))
                    .frame(width: CGFloat(HeatResultLayout.laneBadge), height: CGFloat(HeatResultLayout.laneBadge))
                    .background(laneFill, in: Circle())
                if let photoData {
                    PhotoTile(data: photoData, size: PhotoSize(fittingWidth: HeatResultLayout.photoWidth))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.car.racerName)
                        .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(row.car.caption)
                        .font(.custom(Theme.fontFamily, size: CGFloat(HeatResultLayout.captionSize)))
                        .foregroundStyle(Theme.color(.tan))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HeatResultTimeColumn(row: row)
                    .frame(width: CGFloat(columnWidth), alignment: .trailing)
            }
            .padding(.horizontal, CGFloat(HeatResultLayout.rowPadding))
        }
        .frame(height: CGFloat(HeatResultLayout.rowHeight))
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            if row.isWinner {
                RoundedRectangle(cornerRadius: 20).stroke(Theme.color(.gold), lineWidth: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private var labelWidth: Int {
        switch row.trailing {
        case .winner:
            CondensedFont.measuredWidth(of: "WINNER", size: CGFloat(HeatResultLayout.winnerLabelSize)) + 24
        case .gap(let text):
            CondensedFont.measuredWidth(of: text, size: CGFloat(HeatResultLayout.gapSize))
        case .none: 0
        }
    }

    private var placeBlock: some View {
        HStack(alignment: .top, spacing: 4) {
            if let place = row.place {
                Text("\(place)")
                    .font(CondensedFont.font(size: CGFloat(HeatResultLayout.placeSize)))
                Text(Ordinal.suffix(for: place))
                    .font(CondensedFont.font(size: CGFloat(HeatResultLayout.suffixSize)))
                    .padding(.top, 18)
            }
        }
        .foregroundStyle(Theme.color(.navyDeep))
        .padding(.top, 18)
        .frame(
            width: CGFloat(HeatResultLayout.placeBlockWidth), height: CGFloat(HeatResultLayout.rowHeight),
            alignment: .top
        )
        .background(placeFill)
    }
}

struct HeatResultTimeColumn: View {
    let row: HeatResultRow

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(row.timeText)
                .font(CondensedFont.font(size: CGFloat(HeatResultLayout.timeSize)))
                .foregroundStyle(row.place == nil ? Theme.color(.tan) : Theme.color(.cream))
                .frame(height: CGFloat(HeatResultLayout.timeSize))
            trailing
                .frame(height: CGFloat(HeatResultLayout.trailingLineHeight))
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch row.trailing {
        case .winner:
            Text("WINNER")
                .font(.custom(Theme.fontFamily, size: CGFloat(HeatResultLayout.winnerLabelSize)).weight(.bold))
                .tracking(4)
                .foregroundStyle(Theme.color(.gold))
        case .gap(let text):
            Text(text)
                .font(CondensedFont.font(size: CGFloat(HeatResultLayout.gapSize), weight: 500))
                .foregroundStyle(Theme.color(.tan))
        case .none:
            EmptyView()
        }
    }
}

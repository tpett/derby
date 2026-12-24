import AppKit
import DerbyCore
import SwiftUI

struct StandingsScene: View {
    let model: StandingsModel
    let title: String
    let troopLine: String?
    let logo: NSImage?

    var body: some View {
        VStack(spacing: 0) {
            sceneHeader
            HStack(alignment: .top, spacing: CGFloat(StandingsLayout.columnGap)) {
                table
                StandingsPanelsView(panels: model.panels)
                    .frame(width: CGFloat(StandingsLayout.panelWidth))
            }
            .padding(.horizontal, 64)
            .padding(.vertical, CGFloat(StandingsLayout.verticalPadding))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
    }

    private var sceneHeader: some View {
        let qualifier = model.qualifier.uppercased()
        let trailingWidth =
            SceneText.labelWidth(qualifier, size: 30, tracking: 4) + 20
            + CondensedFont.measuredWidth(of: "STANDINGS", size: CGFloat(StandingsLayout.titleSize))
        return PublicSceneHeader(title: title, troopLine: troopLine, logo: logo, trailingWidth: trailingWidth) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(qualifier)
                    .font(.custom(Theme.fontFamily, size: 30).weight(.semibold))
                    .tracking(4)
                    .foregroundStyle(Theme.color(.tan))
                    .lineLimit(1)
                Text("STANDINGS")
                    .font(CondensedFont.font(size: CGFloat(StandingsLayout.titleSize)))
                    .foregroundStyle(Theme.color(.orange))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private var table: some View {
        VStack(spacing: CGFloat(StandingsLayout.rowGap)) {
            header
            ForEach(model.rows, id: \.entry) { StandingsRowView(row: $0, showsLevel: model.showsLevel) }
            if model.pageCount > 1 {
                Text("Page \(model.page + 1) of \(model.pageCount)")
                    .font(.custom(Theme.fontFamily, size: CGFloat(StandingsLayout.headerLabelSize)).weight(.semibold))
                    .foregroundStyle(Theme.color(.tan))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, CGFloat(StandingsLayout.rowPadding))
                    .frame(height: CGFloat(StandingsLayout.footerHeight))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        let font = Font.custom(Theme.fontFamily, size: CGFloat(StandingsLayout.headerLabelSize)).weight(.semibold)
        return HStack(spacing: 0) {
            Text("RANK").frame(width: CGFloat(StandingsLayout.rankWidth), alignment: .leading)
            Text("CAR").frame(width: CGFloat(StandingsLayout.carWidth), alignment: .leading)
            Text("RACER").frame(maxWidth: .infinity, alignment: .leading)
            Text("AVG TIME").frame(width: CGFloat(StandingsLayout.timeWidth), alignment: .trailing)
            Text("BEST RUN").frame(width: CGFloat(StandingsLayout.timeWidth), alignment: .trailing)
        }
        .font(font)
        .tracking(3)
        .foregroundStyle(Theme.color(.tan))
        .padding(.horizontal, CGFloat(StandingsLayout.rowPadding))
        .frame(height: CGFloat(StandingsLayout.headerHeight))
        .accessibilityHidden(true)
    }
}

private struct StandingsRowView: View {
    let row: StandingsRow
    let showsLevel: Bool

    private var rankColor: Color {
        switch row.rankStyle {
        case .gold: Theme.color(.gold)
        case .silver: Theme.color(.silver)
        case .bronze: Theme.color(.bronze)
        case .plain: Theme.color(.tan)
        }
    }

    var body: some View {
        let detail = CGFloat(StandingsLayout.detailSize)
        let level = row.levelName.map {
            CondensedFont.measuredWidth(of: $0, size: CGFloat(StandingsLayout.levelLabelSize), weight: 600)
        }
        let box = StandingsLayout.nameBoxWidth(levelLabelWidth: level)
        let base = NameSize.standings
        let fit = StandingsLayout.nameFit(
            naturalWidth: CondensedFont.measuredWidth(of: row.racerName, size: CGFloat(base), weight: 700),
            boxWidth: box)
        HStack(spacing: 0) {
            Text(row.placeText)
                .font(CondensedFont.font(size: CGFloat(StandingsLayout.rankSize)))
                .foregroundStyle(rankColor)
                .frame(width: CGFloat(StandingsLayout.rankWidth), alignment: .leading)
            Text(row.carText)
                .font(CondensedFont.font(size: detail, weight: 700))
                .foregroundStyle(Theme.color(.tan))
                .frame(width: CGFloat(StandingsLayout.carWidth), alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: CGFloat(StandingsLayout.levelGap)) {
                Text(row.racerName)
                    .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let name = row.levelName {
                    Text(name)
                        .font(
                            .custom(Theme.fontFamily, size: CGFloat(StandingsLayout.levelLabelSize)).weight(.semibold)
                        )
                        .foregroundStyle(Theme.color(.tan))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.averageText)
                .font(CondensedFont.font(size: detail, weight: 700))
                .foregroundStyle(row.isProvisional ? Theme.color(.tan) : Theme.color(.cream))
                .frame(width: CGFloat(StandingsLayout.timeWidth), alignment: .trailing)
            Text(row.bestRunText)
                .font(CondensedFont.font(size: detail, weight: 700))
                .foregroundStyle(Theme.color(.tan))
                .frame(width: CGFloat(StandingsLayout.timeWidth), alignment: .trailing)
        }
        .padding(.horizontal, CGFloat(StandingsLayout.rowPadding))
        .frame(height: CGFloat(StandingsLayout.rowHeight))
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            if row.emphasized {
                RoundedRectangle(cornerRadius: 14).stroke(Theme.color(.gold), lineWidth: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }
}

private struct StandingsPanelsView: View {
    let panels: StandingsPanels

    private var value: Font { CondensedFont.font(size: CGFloat(StandingsLayout.panelValueSize)) }

    private func valueText(_ text: String) -> some View {
        Text(text)
            .font(value)
            .frame(height: CGFloat(StandingsLayout.panelValueSize), alignment: .leading)
    }

    var body: some View {
        VStack(spacing: CGFloat(StandingsLayout.panelGap)) {
            panel("Fastest single run") {
                if let fastest = panels.fastest {
                    valueText(fastest.timeText).foregroundStyle(Theme.color(.orange))
                    fastestName(fastest)
                } else {
                    valueText(StandingsModel.dash).foregroundStyle(Theme.color(.tan))
                }
            }
            panel("Heats complete") {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    valueText("\(panels.heatsComplete)")
                    Text("of \(panels.heatsTotal)")
                        .font(.custom(Theme.fontFamily, size: 36).weight(.medium))
                        .foregroundStyle(Theme.color(.tan))
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.color(.navyDeep))
                        Capsule().fill(Theme.color(.orange))
                            .frame(width: proxy.size.width * CGFloat(panels.progress) / 100)
                    }
                }
                .frame(height: CGFloat(StandingsLayout.panelBarHeight))
                .accessibilityHidden(true)
            }
            panel("Racers in the field") {
                valueText("\(panels.fieldCount)")
                Text(panels.note)
                    .font(.custom(Theme.fontFamily, size: CGFloat(StandingsLayout.panelDetailSize)))
                    .foregroundStyle(Theme.color(.tan))
                    .lineLimit(3)
                    .frame(height: CGFloat(StandingsLayout.panelNoteHeight), alignment: .topLeading)
            }
        }
    }

    private func fastestName(_ fastest: FastestRun) -> some View {
        let base = NameSize.standings
        let fit = StandingsLayout.fastestNameFit(
            naturalWidth: CondensedFont.measuredWidth(of: fastest.racerName, size: CGFloat(base), weight: 700))
        return VStack(alignment: .leading, spacing: 0) {
            Text(fastest.racerName)
                .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: CGFloat(StandingsLayout.panelNameLine), alignment: .leading)
            Text(fastest.caption ?? " ")
                .font(.custom(Theme.fontFamily, size: CGFloat(StandingsLayout.panelDetailSize)))
                .foregroundStyle(Theme.color(.tan))
                .lineLimit(1)
                .frame(height: CGFloat(StandingsLayout.panelCaptionLine), alignment: .leading)
        }
    }

    private func panel<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CGFloat(StandingsLayout.panelSpacing)) {
            Text(label.uppercased())
                .font(.custom(Theme.fontFamily, size: CGFloat(StandingsLayout.panelLabelSize)).weight(.semibold))
                .tracking(3)
                .foregroundStyle(Theme.color(.tan))
                .frame(height: CGFloat(StandingsLayout.panelLabelLine), alignment: .leading)
            content()
        }
        .padding(.horizontal, CGFloat(StandingsLayout.panelHorizontalPadding))
        .padding(.vertical, CGFloat(StandingsLayout.panelPadding))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

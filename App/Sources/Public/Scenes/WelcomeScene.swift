import AppKit
import DerbyCore
import SwiftUI

struct WelcomeScene: View {
    let model: WelcomeModel
    let logo: NSImage?
    let photos: any PhotoProvider
    let captions: [EntryID: WelcomeModel.Caption]
    let slideshowSeed: UInt64
    let startedAt: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            WelcomeTextColumn(model: model, logo: logo)
                .padding(.leading, CGFloat(model.centersText ? 0 : WelcomeLayout.leftLeading))
                .padding(.trailing, CGFloat(model.centersText ? 0 : WelcomeLayout.leftTrailing))
                .padding(.vertical, CGFloat(WelcomeLayout.verticalPadding))
                .frame(width: CGFloat(model.showsSlideshow ? WelcomeLayout.leftWidth : 1920))
            if model.showsSlideshow {
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    let slide = Slideshow.slide(atElapsedSeconds: Int(context.date.timeIntervalSince(startedAt)))
                    panel(entry: Slideshow(entries: model.slides, seed: slideshowSeed).entry(atSlide: slide))
                }
                .padding(.trailing, 96)
                .padding(.vertical, CGFloat(WelcomeLayout.verticalPadding))
                .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.color(.navyDeep))
        .foregroundStyle(Theme.color(.cream))
    }

    private func panel(entry: EntryID?) -> some View {
        ZStack {
            if let entry {
                PhotoTile(image: photos.photoImage(for: entry), size: WelcomeLayout.photoSize)
                if let caption = captions[entry] {
                    WelcomeCaptionView(caption: caption)
                        .frame(height: CGFloat(WelcomeLayout.captionHeight))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .frame(width: CGFloat(WelcomeLayout.panelWidth), height: CGFloat(WelcomeLayout.panelHeight))
        .background(Theme.color(.navy), in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.color(.navyLine), lineWidth: 3))
        .id(entry)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: entry)
        .accessibilityElement(children: .combine)
    }
}

struct WelcomeCaptionView: View {
    let caption: WelcomeModel.Caption

    var body: some View {
        let fit = PublicFit.name(
            baseSize: NameSize.welcome,
            naturalWidth: CondensedFont.measuredWidth(
                of: caption.racer, size: CGFloat(NameSize.welcome), weight: 700),
            boxWidth: WelcomeLayout.panelWidth)
        VStack(spacing: 6) {
            Text(caption.racer)
                .font(CondensedFont.font(size: CGFloat(fit.size), weight: 700))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: CGFloat(fit.size))
            Text(caption.car)
                .font(.custom(Theme.fontFamily, size: CGFloat(WelcomeLayout.carCaptionSize)))
                .foregroundStyle(Theme.color(.tan))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: CGFloat(WelcomeLayout.carLineHeight))
        }
        .frame(width: CGFloat(WelcomeLayout.panelWidth))
    }
}

struct WelcomeTextColumn: View {
    let model: WelcomeModel
    let logo: NSImage?

    var body: some View {
        let logoSize = logo.flatMap {
            LogoPlacement.welcome.fit(imageWidth: $0.pixelSize.width, imageHeight: $0.pixelSize.height)
        }
        let title = WelcomeTitle.fit(
            model.title.uppercased(), baseSize: WelcomeLayout.titleBaseSize,
            boxWidth: WelcomeLayout.titleBoxWidth
        ) { CondensedFont.measuredWidth(of: $0, size: CGFloat($1), weight: 800) }
        let alignment: HorizontalAlignment = model.centersText ? .center : .leading
        return VStack(alignment: alignment, spacing: 0) {
            VStack(alignment: alignment, spacing: 20) {
                HStack(spacing: 20) {
                    if let logo, let logoSize {
                        Image(nsImage: logo).resizable().interpolation(.high)
                            .frame(width: CGFloat(logoSize.width), height: CGFloat(logoSize.height))
                            .accessibilityHidden(true)
                    }
                    if let troop = model.troopLine {
                        Text(troop.uppercased())
                            .font(SceneText.label(WelcomeLayout.troopSize))
                            .tracking(CGFloat(WelcomeLayout.troopSize) * 0.18)
                            .foregroundStyle(Theme.color(.tan))
                            .lineLimit(1)
                    }
                }
                VStack(alignment: alignment, spacing: 0) {
                    ForEach(Array(title.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(CondensedFont.font(size: CGFloat(title.size)))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(height: CGFloat(title.size * WelcomeLayout.titleLineHeightPercent / 100))
                    }
                }
                .frame(
                    maxWidth: CGFloat(WelcomeLayout.titleBoxWidth), alignment: model.centersText ? .center : .leading)
                Capsule().fill(Theme.color(.orange)).frame(width: 220, height: 10)
            }
            Spacer(minLength: 40)
            VStack(spacing: 0) {
                ForEach(Array(model.rows.enumerated()), id: \.offset) { index, row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.label.uppercased())
                            .font(CondensedFont.font(size: CGFloat(WelcomeLayout.rowLabelSize), weight: 700))
                            .tracking(CGFloat(WelcomeLayout.rowLabelSize) * 0.05)
                        Spacer(minLength: 24)
                        Text(row.time)
                            .font(CondensedFont.font(size: CGFloat(WelcomeLayout.rowLabelSize), weight: 700))
                            .foregroundStyle(Theme.color(.orange))
                    }
                    .frame(height: CGFloat(WelcomeLayout.rowLineHeight))
                    .padding(.vertical, 22)
                    .overlay(alignment: .top) { Theme.color(.navyLine).frame(height: 2) }
                    .overlay(alignment: .bottom) {
                        if index == model.rows.count - 1 { Theme.color(.navyLine).frame(height: 2) }
                    }
                }
            }
            .frame(maxWidth: model.centersText ? CGFloat(WelcomeLayout.titleBoxWidth) : .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

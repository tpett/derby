import DerbyCore
import DerbyEngine

struct WelcomeModel: Equatable {
    struct Row: Equatable {
        var label: String
        var time: String
    }

    struct Caption: Equatable {
        var racer: String
        var car: String
    }

    var title: String
    var troopLine: String?
    var rows: [Row]
    var slides: [EntryID]

    var showsSlideshow: Bool { !slides.isEmpty }
    var centersText: Bool { slides.isEmpty }

    static func make(
        title: String, troopLine: String?, times: WelcomeTimes, entries: [Entry], showPhotos: Bool,
        photos: some PhotoProvider
    ) -> WelcomeModel {
        let rows = [
            ("Check-in & inspection", times.checkin), ("Racing begins", times.racing), ("Awards", times.awards),
        ].compactMap { label, time -> Row? in
            guard let time = time?.trimmingCharacters(in: .whitespacesAndNewlines), !time.isEmpty else { return nil }
            return Row(label: label, time: time)
        }
        let active = entries.filter(\.isActiveInLineup).map(\.id)
        let slides = PhotoAvailability.shown(entries: active, showPhotos: showPhotos, provider: photos).sorted()
        return WelcomeModel(
            title: title, troopLine: troopLine.flatMap(PublicFit.welcomeTroopLine), rows: rows, slides: slides)
    }

    static func caption(for entry: Entry) -> Caption {
        Caption(racer: entry.racerName, car: entry.carName)
    }
}

enum WelcomeLayout {
    static let leftWidth = 1000
    static let leftLeading = 96
    static let leftTrailing = 72
    static let verticalPadding = 80
    static let panelWidth = 1920 - leftWidth - 96
    static let panelHeight = 1080 - 160
    static let photoSize = PhotoSize(fittingWidth: panelWidth)
    static let titleBaseSize = 196
    static let titleBoxWidth = leftWidth - leftLeading - leftTrailing
    static let troopSize = PublicFit.label(requestedSize: 30)
    static let rowLabelSize = 52
    static let carCaptionSize = PublicFit.label(requestedSize: 30)
    static let carLineHeight = 41
    static let rowLineHeight = 62
    static let titleLineHeightPercent = 92
    static let captionHeight = (panelHeight - photoSize.height) / 2
}

enum WelcomeTitle {
    struct Fit: Equatable {
        var lines: [String]
        var size: Int
        var truncates: Bool
    }

    static func fit(_ title: String, baseSize: Int, boxWidth: Int, measure: (String, Int) -> Int) -> Fit {
        let words = title.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return Fit(lines: [], size: baseSize, truncates: false) }
        var candidates = [[words.joined(separator: " ")]]
        for split in 1..<max(1, words.count) {
            candidates.append([
                words[..<split].joined(separator: " "), words[split...].joined(separator: " "),
            ])
        }
        let fits = candidates.map { lines -> Fit in
            let natural = lines.map { measure($0, baseSize) }.max() ?? 0
            let fit = PublicFit.headerTitle(baseSize: baseSize, naturalWidth: natural, boxWidth: boxWidth)
            return Fit(lines: lines, size: fit.size, truncates: fit.truncates)
        }
        return fits.indices.min {
            let (a, b) = (fits[$0], fits[$1])
            if a.size != b.size { return a.size > b.size }
            if a.truncates != b.truncates { return !a.truncates }
            if a.lines.count != b.lines.count { return a.lines.count < b.lines.count }
            return widest(candidates[$0], baseSize, measure) < widest(candidates[$1], baseSize, measure)
        }.map { fits[$0] }!
    }

    private static func widest(_ lines: [String], _ size: Int, _ measure: (String, Int) -> Int) -> Int {
        lines.map { measure($0, size) }.max() ?? 0
    }
}

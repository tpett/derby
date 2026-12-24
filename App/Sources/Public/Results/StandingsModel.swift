import DerbyCore

struct StandingsInput {
    var group: DisplayGroup
    var standings: Standings
    var entries: [Entry]
    var levelNames: [LevelID: String]
    var runs: [Run]
    var heats: [Heat]
    var dropSlowest: Bool
    var topN: Int?
    var heatsComplete: Int
    var heatsTotal: Int
    var page: Int
}

enum RankStyle: Equatable {
    case gold, silver, bronze, plain
}

struct StandingsRow: Equatable {
    var entry: EntryID
    var placeText: String
    var carText: String
    var racerName: String
    var levelName: String?
    var averageText: String
    var bestRunText: String
    var rankStyle: RankStyle
    var emphasized: Bool
    var isProvisional: Bool
    var carNumber: Int?

    var accessibilityLabel: String {
        var parts = ["Place \(placeText)", racerName]
        if let carNumber { parts.append("car \(carNumber)") }
        if let levelName { parts.append(levelName) }
        switch averageText {
        case StandingsModel.incompleteText: parts.append("average incomplete")
        case StandingsModel.dash: parts.append("no average yet")
        default: parts.append("average \(averageText) seconds" + (isProvisional ? " so far" : ""))
        }
        if bestRunText != StandingsModel.dash { parts.append("best run \(bestRunText) seconds") }
        return parts.joined(separator: ", ")
    }
}

struct FastestRun: Equatable {
    var timeText: String
    var racerName: String
    var caption: String?
}

struct StandingsPanels: Equatable {
    var fastest: FastestRun?
    var heatsComplete: Int
    var heatsTotal: Int
    var fieldCount: Int
    var note: String

    var progress: Int {
        guard heatsTotal > 0 else { return 0 }
        return min(100, max(0, heatsComplete) * 100 / heatsTotal)
    }
}

struct StandingsModel: Equatable {
    var qualifier: String
    var rows: [StandingsRow]
    var page: Int
    var pageCount: Int
    var showsLevel: Bool
    var panels: StandingsPanels

    static let dash = "–"
    static let incompleteText = "Incomplete"

    static func make(_ input: StandingsInput) -> StandingsModel {
        let group = input.group
        let stage: HeatStage = group == .champion ? .champion : .main
        let byID = Dictionary(input.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let members = memberIDs(input)
        let counting = Scoring.countingRuns(
            runs: input.runs.filter { members.contains($0.entryID) }, heats: input.heats, stage: stage)
        var best: [EntryID: Int] = [:]
        for run in counting.values {
            guard let time = run.finishedTimeUs else { continue }
            best[run.entryID] = min(best[run.entryID] ?? time, time)
        }

        let showsLevel = group == .allLevels || group == .champion
        let awards = group != .allLevels
        let all = input.standings.rows.map { row -> StandingsRow in
            let entry = byID[row.entry]
            let colored = awards && !row.isProvisional
            return StandingsRow(
                entry: row.entry, placeText: String(row.place),
                carText: entry?.carNumber.map { "#\($0)" } ?? dash,
                racerName: entry?.racerName ?? "",
                levelName: showsLevel ? entry?.levelID.flatMap { input.levelNames[$0] } : nil,
                averageText: averageText(row.score),
                bestRunText: best[row.entry].map { RaceTimeText.fourDecimals(microseconds: $0) } ?? dash,
                rankStyle: colored ? style(place: row.place) : .plain,
                emphasized: colored && row.place == 1, isProvisional: row.isProvisional,
                carNumber: entry?.carNumber)
        }

        let places = input.standings.rows.map(\.place)
        let visible = DisplayPaging.visibleRows(places: places, topN: input.topN)
        let pageCount = DisplayPaging.pageCount(places: places, topN: input.topN)
        let page = ((input.page % pageCount) + pageCount) % pageCount
        let start = page * DisplayPaging.rowsPerPage
        let rows = Array(all[start..<min(visible, start + DisplayPaging.rowsPerPage)])

        return StandingsModel(
            qualifier: qualifier(input), rows: rows, page: page, pageCount: pageCount,
            showsLevel: showsLevel,
            panels: StandingsPanels(
                fastest: fastest(counting.values, byID: byID), heatsComplete: input.heatsComplete,
                heatsTotal: input.heatsTotal, fieldCount: members.count,
                note: "Every car runs every lane." + (input.dropSlowest ? " The slowest run is dropped." : "")))
    }

    private static func style(place: Int) -> RankStyle {
        switch place {
        case 1: .gold
        case 2: .silver
        case 3: .bronze
        default: .plain
        }
    }

    private static func averageText(_ score: CarScore) -> String {
        switch score.state {
        case .complete(let average): AverageText.format(average)
        case .incomplete: incompleteText
        case .provisional(_, let average): average.map(AverageText.format) ?? dash
        }
    }

    private static func memberIDs(_ input: StandingsInput) -> Set<EntryID> {
        let active = input.entries.filter { !$0.isWithdrawn && !$0.isRemoved }
        switch input.group {
        case .champion: return Set(input.standings.rows.map(\.entry))
        case .level(let id): return Set(active.filter { $0.class == .official && $0.levelID == id }.map(\.id))
        case .open: return Set(active.filter { $0.class == .open }.map(\.id))
        case .allLevels: return Set(active.filter { $0.class == .official && $0.levelID != nil }.map(\.id))
        }
    }

    private static func fastest(_ runs: some Collection<Run>, byID: [EntryID: Entry]) -> FastestRun? {
        let ordered = runs.sorted { ($0.entryID, $0.lane) < ($1.entryID, $1.lane) }
        guard let run = Scoring.fastestSingleRun(in: ordered), let time = run.finishedTimeUs,
            let entry = byID[run.entryID]
        else { return nil }
        return FastestRun(
            timeText: RaceTimeText.fourDecimals(microseconds: time), racerName: entry.racerName,
            caption: entry.carNumber.map { "Car \($0)" })
    }

    private static func qualifier(_ input: StandingsInput) -> String {
        let name: String =
            switch input.group {
            case .allLevels: "All levels"
            case .level(let id): input.levelNames[id] ?? "Level"
            case .open: "Open class"
            case .champion: ChampionLabels.race
            }
        return input.heatsComplete > 0 ? "\(name) · After heat \(input.heatsComplete)" : name
    }
}

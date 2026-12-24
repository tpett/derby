import DerbyCore
import DerbyEngine

struct ChampionConfirmation: Equatable {
    struct UnsettledLine: Equatable {
        var levelName: String
        var reasons: [String]
    }

    struct LevelCount: Equatable {
        var levelName: String
        var finalists: Int

        var text: String { "\(levelName): \(finalists.count("finalist"))" }
    }

    var title: String
    var confirmLabel: String
    var unsettled: [UnsettledLine]
    var levels: [LevelCount]
    var finalistCount: Int
    var heatCount: Int
    var smallFinalWarning: String?
    var rebuildWarning: String?

    static func make(
        selection: FinalistSelection, levels: [Level], laneCount: Int, championHeats: [ScheduledHeat]
    ) -> ChampionConfirmation {
        let ordered = levels.filter { $0.enabled && $0.id != nil }
            .sorted { ($0.sortOrder, $0.id!) < ($1.sortOrder, $1.id!) }
        let names = Dictionary(
            levels.compactMap { level in level.id.map { ($0, level.name) } },
            uniquingKeysWith: { first, _ in first })
        let name = { (id: LevelID) in names[id] ?? "Level \(id.rawValue)" }
        let rebuild = rebuildWarning(championHeats)
        let unsettled = selection.unsettled
            .sorted { rank($0.level, in: ordered) < rank($1.level, in: ordered) }
            .map { UnsettledLine(levelName: name($0.level), reasons: $0.reasons.map(reason)) }
        return ChampionConfirmation(
            title: unsettled.isEmpty ? "Build the champion race again?" : "Some levels are not settled",
            confirmLabel: unsettled.isEmpty ? "Rebuild champion race" : "Build anyway",
            unsettled: unsettled,
            levels: ordered.map { level in
                LevelCount(
                    levelName: level.name,
                    finalists: selection.finalists.filter { $0.level == level.id }.count)
            },
            finalistCount: selection.finalistCount,
            heatCount: Champion.heatCount(finalists: selection.finalistCount, laneCount: laneCount),
            smallFinalWarning: smallFinal(selection, name: name),
            rebuildWarning: rebuild)
    }

    private static func rank(_ id: LevelID, in levels: [Level]) -> Int {
        levels.firstIndex { $0.id == id } ?? Int.max
    }

    private static func reason(_ reason: UnsettledReason) -> String {
        switch reason {
        case .unfinished: "Cars still have heats to run"
        case .voided: "A heat was voided"
        case .tied: "A tie is not settled"
        }
    }

    private static func smallFinal(_ selection: FinalistSelection, name: (LevelID) -> String)
        -> String?
    {
        guard selection.isSmallFinal, selection.finalistCount > 0 else { return nil }
        let missing = selection.levelsWithoutFinalists.map(name).joined(separator: ", ")
        let cars = selection.finalistCount
        return "Small final: no finalist from \(missing). Only \(cars) \(cars == 1 ? "car will" : "cars will") race."
    }

    private static func rebuildWarning(_ heats: [ScheduledHeat]) -> String? {
        let live = heats.filter { $0.status != .voided }
        let raced = live.filter { $0.status == .done }.count
        let unraced = live.count - raced
        let kept = "leave the champion standings."
        switch (unraced, raced) {
        case (0, 0):
            return nil
        case (_, 0):
            return "Building again deletes the \(unraced) champion heats that have not run."
        case (0, _):
            return "Building again voids the \(raced) champion heats already raced. "
                + "Their runs are kept but \(kept)"
        default:
            let verb = unraced == 1 ? "has" : "have"
            return "Building again deletes \(unraced.count("champion heat")) that \(verb) not run "
                + "and voids \(raced) already raced. Raced runs are kept but \(kept)"
        }
    }
}

struct ChampionFinalistBanner: Equatable {
    var headline: String
    var details: [String]

    static func make(change: FinalistChange?, roster: [Entry]) -> ChampionFinalistBanner? {
        guard let change else { return nil }
        let numbers = Dictionary(
            roster.map { ($0.id, $0.carNumber) }, uniquingKeysWith: { first, _ in first })
        let label = { (id: EntryID) -> String in
            numbers[id].flatMap { $0 }.map { "#\($0)" } ?? "a car without a number"
        }
        var details: [String] = []
        if !change.added.isEmpty {
            details.append("Now a finalist: " + change.added.map(label).joined(separator: ", "))
        }
        if !change.removed.isEmpty {
            details.append(
                "No longer a finalist: " + change.removed.map(label).joined(separator: ", "))
        }
        return ChampionFinalistBanner(
            headline: "Who should be a finalist changed. The champion race was not changed.",
            details: details)
    }
}

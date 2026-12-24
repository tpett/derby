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
        selection: FinalistSelection, levels: [Level], laneCount: Int, deleting: Int = 0,
        voiding: Int = 0
    ) -> ChampionConfirmation {
        let ordered = levels.filter { $0.enabled && $0.id != nil }
            .sorted { ($0.sortOrder, $0.id!) < ($1.sortOrder, $1.id!) }
        let names = Dictionary(
            levels.compactMap { level in level.id.map { ($0, level.name) } },
            uniquingKeysWith: { first, _ in first })
        let name = { (id: LevelID) in names[id] ?? "Level \(id.rawValue)" }
        let rebuild = rebuildWarning(deleting: deleting, voiding: voiding)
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

    private static func rebuildWarning(deleting: Int, voiding: Int) -> String? {
        let kept = "leave the champion standings."
        switch (deleting, voiding) {
        case (0, 0):
            return nil
        case (_, 0):
            let heats = deleting == 1 ? "1 champion heat that has" : "\(deleting) champion heats that have"
            return "Building again deletes the \(heats) not run."
        case (0, _):
            return "Building again voids the \(voiding.count("champion heat")) already raced. "
                + "Their runs are kept but \(kept)"
        default:
            let verb = deleting == 1 ? "has" : "have"
            return "Building again deletes \(deleting.count("champion heat")) that \(verb) not run "
                + "and voids \(voiding) already raced. Raced runs are kept but \(kept)"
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

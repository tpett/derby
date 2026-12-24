import DerbyCore
import DerbyStore

/// The champion race as the operator and the public window see it. Recomputed on every reload.
public struct ChampionSnapshot: Sendable, Equatable {
    public var isEnabled: Bool
    /// Who would race today: finalist count, small-final flag and unsettled levels.
    public var selection: FinalistSelection
    /// Heats a build would make for the current selection.
    public var heatCount: Int
    /// A champion heat that is not voided exists.
    public var isBuilt: Bool
    /// Cars seated in the built race, ascending.
    public var entrants: [EntryID]
    /// Set when the built race no longer matches who should race it. Nothing is changed for it.
    public var finalistChange: FinalistChange?
    /// Champion-stage standings of the built race; nil until one is built.
    public var standings: Standings?

    static let off = ChampionSnapshot(
        isEnabled: false,
        selection: FinalistSelection(finalists: [], unsettled: [], levelsWithoutFinalists: []),
        heatCount: 0, isBuilt: false, entrants: [], finalistChange: nil, standings: nil)
}

/// Stored state the champion race is derived from.
struct ChampionFacts {
    var levels: [Level]
    var entries: [Entry]
    var runs: [RunRecord]
    var heats: [HeatRecord]
    var lanes: [HeatLaneRecord]
    var rounds: [RunOffRound]
    var settings: Settings

    static func load(in tx: AuditTransaction) throws -> ChampionFacts {
        ChampionFacts(
            levels: try tx.levelRecords().map(Level.init(record:)),
            entries: try tx.entryRecords().map(Entry.init(record:)),
            runs: try tx.runRecords(), heats: try tx.heatRecords(),
            lanes: try tx.heatLaneRecords(), rounds: try tx.runOffRounds().map(\.round),
            settings: try tx.settingsRecord().settings)
    }

    /// Cars seated in a champion heat that was not voided.
    static func entrants(heats: [HeatRecord], lanes: [HeatLaneRecord]) -> Set<EntryID> {
        let live = Set(heats.filter { $0.stage == .champion && $0.status != .voided }.map(\.id!))
        return Set(lanes.filter { live.contains($0.heatID) }.map { EntryID($0.entryID) })
    }

    var entrants: Set<EntryID> { Self.entrants(heats: heats, lanes: lanes) }

    var isBuilt: Bool { heats.contains { $0.stage == .champion && $0.status != .voided } }

    var lineups: [HeatLineup] {
        ScheduleDomain.lineups(
            heats: heats, lanes: lanes, runs: runs, laneCount: settings.laneCount)
    }

    func selection(lineups: [HeatLineup]) -> FinalistSelection {
        Champion.finalists(
            entries: entries, levels: levels, runs: runs.map(Run.init(record:)),
            heats: lineups.map(\.heat), lineups: lineups, runOffs: rounds, settings: settings)
    }

    func snapshot() -> ChampionSnapshot {
        let built = isBuilt
        guard settings.championEnabled || built else { return .off }
        let lineups = lineups
        let selection = selection(lineups: lineups)
        let seated = entrants
        return ChampionSnapshot(
            isEnabled: settings.championEnabled, selection: selection,
            heatCount: Champion.heatCount(
                finalists: selection.finalistCount, laneCount: settings.laneCount),
            isBuilt: built, entrants: seated.sorted(),
            finalistChange: built
                ? Champion.finalistChange(entrants: seated, selection: selection) : nil,
            standings: built
                ? Ranking.championStandings(
                    finalists: seated, entries: entries, runs: runs.map(Run.init(record:)),
                    heats: lineups.map(\.heat), runOffs: rounds, settings: settings) : nil)
    }
}

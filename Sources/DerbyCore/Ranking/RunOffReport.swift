public enum TieReason: Sendable, Hashable {
    /// The tied place is at or inside the awards.
    case award
    /// The tie spans the champion race's finalist cut.
    case finalistCut
}

/// Cars sharing a place that a run-off must settle, with the state of any run-off for them.
public struct RunOffTie: Sendable, Hashable {
    public var group: RankingGroup
    public var place: Int
    public var entries: [EntryID]
    public var reasons: [TieReason]
    /// A run-off built for exactly these cars that still lacks an accepted result.
    public var openRound: RunOffRound?
    /// Run-offs for exactly these cars that were raced and left them tied.
    public var racedRounds: Int

    public init(
        group: RankingGroup, place: Int, entries: [EntryID], reasons: [TieReason],
        openRound: RunOffRound? = nil, racedRounds: Int = 0
    ) {
        self.group = group
        self.place = place
        self.entries = entries
        self.reasons = reasons
        self.openRound = openRound
        self.racedRounds = racedRounds
    }
}

public enum RunOffRoundStatus: Sendable, Hashable {
    /// Some tied car has no accepted result yet.
    case awaitingResults
    /// The round separated at least two of its cars.
    case settled
    /// Every car finished level, so the tie needs another run-off.
    case tiedAgain
    /// Every heat of the round was voided.
    case abandoned
    /// These cars are no longer tied, so the round is ignored; its heats and runs stay stored.
    case stale
}

public struct RunOffRoundReport: Sendable, Hashable {
    public var round: RunOffRound
    public var status: RunOffRoundStatus
}

public struct RunOffReport: Sendable, Hashable {
    public var ties: [RunOffTie]
    public var rounds: [RunOffRoundReport]

    public static func make(
        levels: [Level], entries: [Entry], runs: [Run], heats: [Heat], rounds: [RunOffRound],
        settings: Settings
    ) -> RunOffReport {
        let orderedLevels = levels.compactMap { level in level.id.map { (level, $0) } }
            .sorted { ($0.0.sortOrder, $0.1) < ($1.0.sortOrder, $1.1) }
        let groups = orderedLevels.map { RankingGroup.level($0.1) } + [.open]

        var ties: [RunOffTie] = []
        var matched = Set<RunOffRound>()
        for group in groups {
            let standings = Ranking.standings(
                group: group, entries: entries, runs: runs, heats: heats, runOffs: rounds,
                settings: settings)
            matched.formUnion(standings.matchedRunOffs)
            ties += listedTies(standings, settings: settings)
        }

        let reports = rounds.map {
            RunOffRoundReport(
                round: $0,
                status: matched.contains($0)
                    ? status(of: $0, runs: runs, heats: heats) : .stale)
        }
        for index in ties.indices {
            let cars = Set(ties[index].entries)
            let same = reports.filter { $0.round.tied == cars }
            ties[index].openRound = same.first { $0.status == .awaitingResults }?.round
            ties[index].racedRounds = same.filter { $0.status == .tiedAgain }.count
        }
        return RunOffReport(ties: ties, rounds: reports)
    }

    private static func status(of round: RunOffRound, runs: [Run], heats: [Heat])
        -> RunOffRoundStatus
    {
        let live = heats.contains {
            round.heatIDs.contains($0.id) && $0.stage == .runoff && $0.status != .voided
        }
        guard live else { return .abandoned }
        guard let ordered = RunOff.order(round, runs: runs, heats: heats) else {
            return .awaitingResults
        }
        return ordered.count > 1 ? .settled : .tiedAgain
    }

    private static func listedTies(_ standings: Standings, settings: Settings) -> [RunOffTie] {
        var found: [[EntryID]: RunOffTie] = [:]
        var order: [[EntryID]] = []
        func add(_ place: Int, _ cars: [EntryID], _ reason: TieReason) {
            let key = cars.sorted()
            if found[key] == nil {
                found[key] = RunOffTie(
                    group: standings.group, place: place, entries: key, reasons: [])
                order.append(key)
            }
            found[key]!.reasons.append(reason)
        }
        for tie in standings.awardTies { add(tie.place, tie.entries, .award) }

        if settings.championEnabled, case .level = standings.group {
            let cut = settings.finalistsPerLevel
            let settled = standings.rows.filter { !$0.isProvisional }
            for (place, rows) in Dictionary(grouping: settled, by: \.place)
            where rows.count > 1 && place <= cut && place + rows.count - 1 > cut {
                add(place, rows.map(\.entry), .finalistCut)
            }
        }
        return order.map { found[$0]! }.sorted { ($0.place, $0.entries[0]) < ($1.place, $1.entries[0]) }
    }
}

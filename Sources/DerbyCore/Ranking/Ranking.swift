public enum RankingGroup: Hashable, Sendable {
    case level(LevelID)
    case open
    /// An audience view across Official levels. No award comes from it.
    case allLevels
    /// The finalists of the champion race; ranked by `Ranking.championStandings`.
    case champion
}

public struct RankedCar: Sendable, Hashable {
    public var entry: EntryID
    public var place: Int
    public var score: CarScore
    /// The car still lacks a counting run in some lane.
    public var isProvisional: Bool
    public var settledByRunOff: Bool
}

/// Cars sharing a place that a run-off must settle because an award place depends on it.
public struct Tie: Sendable, Hashable {
    public var place: Int
    public var entries: [EntryID]

    public init(place: Int, entries: [EntryID]) {
        self.place = place
        self.entries = entries
    }
}

public struct Standings: Sendable, Hashable {
    public var group: RankingGroup
    public var rows: [RankedCar]
    public var awardTies: [Tie]
    /// Rounds built for exactly the cars that were tied at some point, whether or not raced yet.
    /// A round absent here is stale.
    public var matchedRunOffs: [RunOffRound] = []
}

/// A run-off built for one tie. A round applies only while exactly `tied` are still tied.
public struct RunOffRound: Sendable, Hashable {
    public var tied: Set<EntryID>
    public var heatIDs: Set<Int>

    public init(tied: Set<EntryID>, heatIDs: Set<Int>) {
        self.tied = tied
        self.heatIDs = heatIDs
    }
}

public enum Ranking {
    public static func standings(
        group: RankingGroup, entries: [Entry], runs: [Run], heats: [Heat],
        runOffs: [RunOffRound] = [], settings: Settings
    ) -> Standings {
        rank(
            group: group, members: entries.filter { isMember($0, of: group) }, stage: .main,
            awardPlaces: settings.awardsPerLevel, runs: runs, heats: heats, runOffs: runOffs,
            settings: settings)
    }

    /// Ranks `finalists` by their champion-stage runs alone; main-stage runs never count.
    public static func championStandings(
        finalists: Set<EntryID>, entries: [Entry], runs: [Run], heats: [Heat],
        runOffs: [RunOffRound] = [], settings: Settings
    ) -> Standings {
        rank(
            group: .champion,
            members: entries.filter {
                finalists.contains($0.id) && $0.class == .official && !$0.isWithdrawn
                    && !$0.isRemoved
            }, stage: .champion, awardPlaces: Champion.podiumPlaces, runs: runs, heats: heats,
            runOffs: runOffs, settings: settings)
    }

    private static func rank(
        group: RankingGroup, members: [Entry], stage: HeatStage, awardPlaces: Int, runs: [Run],
        heats: [Heat], runOffs: [RunOffRound], settings: Settings
    ) -> Standings {
        let runOffStage: HeatStage = stage == .champion ? .championRunoff : .runoff
        let rounds = RunOff.chronological(
            runOffs.filter { RunOff.stage(of: $0, heats: heats) == runOffStage }, runs: runs)
        let scored =
            members
            .compactMap { entry -> Candidate? in
                let score = Scoring.score(
                    entry: entry.id, runs: runs, heats: heats, stage: stage,
                    laneCount: settings.laneCount, dropSlowest: settings.dropSlowest)
                let candidate = Candidate(entry: entry.id, score: score)
                if group == .open, candidate.isProvisional { return nil }
                return candidate
            }
            .sorted {
                $0.key == $1.key ? $0.entry < $1.entry : $0.key.lexicographicallyPrecedes($1.key)
            }

        var rows: [RankedCar] = []
        var awardTies: [Tie] = []
        var matched: [RunOffRound] = []
        var start = 0
        while start < scored.count {
            var end = start + 1
            while end < scored.count, scored[end].key == scored[start].key { end += 1 }
            let tied = Array(scored[start..<end])
            let settled = !tied[0].isProvisional
            let place = start + 1

            let groups =
                tied.count > 1 && settled
                ? resolve(
                    Set(tied.map(\.entry)), rounds: rounds, runs: runs, heats: heats,
                    matched: &matched)
                : [tied.map(\.entry)]
            let bySplit = groups.count > 1
            var next = place
            for ids in groups {
                for id in ids {
                    let candidate = tied.first { $0.entry == id }!
                    rows.append(
                        RankedCar(
                            entry: id, place: next, score: candidate.score,
                            isProvisional: candidate.isProvisional, settledByRunOff: bySplit))
                }
                if ids.count > 1, settled, group != .allLevels, next <= awardPlaces {
                    awardTies.append(Tie(place: next, entries: ids))
                }
                next += ids.count
            }
            start = end
        }
        return Standings(
            group: group, rows: rows, awardTies: awardTies, matchedRunOffs: matched)
    }

    private static func isMember(_ entry: Entry, of group: RankingGroup) -> Bool {
        guard !entry.isWithdrawn, !entry.isRemoved else { return false }
        switch group {
        case .level(let id): return entry.class == .official && entry.levelID == id
        case .open: return entry.class == .open
        case .allLevels: return entry.class == .official && entry.levelID != nil
        case .champion: return false
        }
    }

    /// Ordered groups of cars still tied after applying every round for exactly this tie.
    private static func resolve(
        _ tied: Set<EntryID>, rounds: [RunOffRound], runs: [Run], heats: [Heat],
        matched: inout [RunOffRound]
    ) -> [[EntryID]] {
        for (index, round) in rounds.enumerated() where round.tied == tied {
            matched.append(round)
            guard let ordered = RunOff.order(round, runs: runs, heats: heats),
                ordered.count > 1
            else { continue }
            let later = Array(rounds[(index + 1)...])
            var inner: [[EntryID]] = []
            for ids in ordered {
                inner +=
                    ids.count > 1
                    ? resolve(Set(ids), rounds: later, runs: runs, heats: heats, matched: &matched)
                    : [ids]
            }
            return inner
        }
        return [tied.sorted()]
    }
}

private struct Candidate {
    var entry: EntryID
    var score: CarScore

    var isProvisional: Bool {
        if case .provisional = score.state { return true }
        return false
    }

    /// Smaller sorts first; equal keys share a place.
    var key: [Int] {
        switch score.state {
        case .complete(let average):
            return [0, average.hundredMicros]
        case .incomplete(let finished, let average):
            guard let average else { return [3] }
            return [1, -finished, average.hundredMicros]
        case .provisional(_, let average):
            guard let average else { return [4] }
            return [2, average.hundredMicros]
        }
    }
}

enum RunOff {
    /// A round is a champion run-off when its heats are; a round with no stored heat is a level one.
    static func stage(of round: RunOffRound, heats: [Heat]) -> HeatStage {
        let champion = heats.contains { $0.stage == .championRunoff && round.heatIDs.contains($0.id) }
        return champion ? .championRunoff : .runoff
    }

    /// Groups of equal finish, best first. `nil` until every tied car has an accepted result.
    static func order(_ round: RunOffRound, runs: [Run], heats: [Heat]) -> [[EntryID]]? {
        let eligible = Set(
            heats.filter {
                round.heatIDs.contains($0.id) && $0.stage == stage(of: round, heats: heats)
                    && $0.status != .voided
            }.map(\.id))
        var latest: [EntryID: Run] = [:]
        for run in runs where run.acceptedAt != nil && eligible.contains(run.heatID) {
            guard round.tied.contains(run.entryID) else { continue }
            if let current = latest[run.entryID], !isLater(run, than: current) { continue }
            latest[run.entryID] = run
        }
        guard latest.count == round.tied.count else { return nil }

        var byTime: [Int?: [EntryID]] = [:]
        for (id, run) in latest { byTime[run.finishedTimeUs, default: []].append(id) }
        let finished = byTime.filter { $0.key != nil }.sorted { $0.key! < $1.key! }
        var groups = finished.map { $0.value.sorted() }
        if let unfinished = byTime[nil] { groups.append(unfinished.sorted()) }
        return groups
    }

    /// Earliest accepted run first, then lowest heat ids; rounds not yet raced go last.
    static func chronological(_ rounds: [RunOffRound], runs: [Run]) -> [RunOffRound] {
        func key(_ round: RunOffRound) -> (Int64, [Int]) {
            let accepted = runs.compactMap { run in
                round.heatIDs.contains(run.heatID) ? run.acceptedAt : nil
            }
            return (accepted.min() ?? Int64.max, round.heatIDs.sorted())
        }
        let keyed = rounds.map { ($0, key($0)) }
        return keyed.sorted {
            $0.1.0 == $1.1.0
                ? $0.1.1.lexicographicallyPrecedes($1.1.1) : $0.1.0 < $1.1.0
        }.map(\.0)
    }

    private static func isLater(_ a: Run, than b: Run) -> Bool {
        (a.acceptedAt!, a.attempt, a.heatID) > (b.acceptedAt!, b.attempt, b.heatID)
    }
}

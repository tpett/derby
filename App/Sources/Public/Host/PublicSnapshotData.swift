import DerbyCore
import DerbyEngine

/// What the public scenes read from a snapshot, derived once per snapshot.
struct PublicSnapshotData {
    struct Progress: Equatable {
        var complete: Int
        var total: Int
    }

    let snapshot: EngineSnapshot

    init(_ snapshot: EngineSnapshot) {
        self.snapshot = snapshot
    }

    var sceneHeats: [SceneHeat] { snapshot.schedule.heats.map(SceneHeat.init) }

    var levelNames: [LevelID: String] {
        Dictionary(
            snapshot.levels.compactMap { level in level.id.map { ($0, level.name) } },
            uniquingKeysWith: { first, _ in first })
    }

    var runs: [Run] {
        snapshot.runs.map {
            Run(
                heatID: $0.heatID, attempt: $0.attempt, lane: $0.lane, entryID: $0.entry,
                timeUs: $0.timeUs, outcome: $0.outcome, acceptedAt: $0.isAccepted ? 1 : nil)
        }
    }

    var coreHeats: [Heat] {
        let raced = Set(snapshot.runs.filter(\.isAccepted).map(\.heatID))
        return snapshot.schedule.heats.map {
            Heat(
                id: $0.id, stage: $0.stage, kind: $0.kind, sequence: $0.sequence, counts: $0.counts,
                status: $0.status, hasAcceptedRuns: raced.contains($0.id))
        }
    }

    /// The heat on the track, else the next one waiting, else the last one raced.
    var nowRacingHeat: SceneHeat? {
        let heats = sceneHeats
        let active = heats.filter { [.staged, .armed, .running].contains($0.status) }
            .min { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
        return active ?? SceneHeat.queuedInOrder(heats).first
            ?? heats.filter { $0.status == .done }.max { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
    }

    /// Runs are listed in the order they were written, so the last accepted run names the heat.
    var latestAcceptedHeat: Int? {
        snapshot.runs.last(where: \.isAccepted)?.heatID
    }

    func hasTimerResult(heat: Int) -> Bool {
        snapshot.runs.contains { $0.heatID == heat && !$0.isAccepted }
    }

    func standings(for group: DisplayGroup) -> Standings {
        switch group {
        case .champion:
            return snapshot.champion.standings ?? emptyStandings
        case .allLevels, .open, .level:
            return Ranking.standings(
                group: Self.rankingGroup(group), entries: snapshot.roster, runs: runs, heats: coreHeats,
                runOffs: snapshot.runOffs.rounds.map {
                    RunOffRound(tied: Set($0.entries), heatIDs: Set($0.heatIDs))
                },
                settings: snapshot.settings)
        }
    }

    func progress(for group: DisplayGroup) -> Progress {
        let stage: HeatStage = group == .champion ? .champion : .main
        let counted = snapshot.schedule.heats.filter { heat in
            guard heat.stage == stage, heat.status != .voided else { return false }
            let heatGroup = DisplayGroup(heatGroupKey: heat.groupKey)
            return group == .allLevels || heatGroup == group || heatGroup == .allLevels
        }
        return Progress(complete: counted.filter { $0.status == .done }.count, total: counted.count)
    }

    func podiumSteps(for group: PodiumGroup) -> [PodiumStep] {
        PodiumModel.steps(
            standings: standings(for: Self.displayGroup(group)), entries: snapshot.roster,
            awardsPerLevel: snapshot.settings.awardsPerLevel)
    }

    var designAwardGroups: [DesignAwardGroup] {
        DesignAwardGroups.groups(report: snapshot.judging.report)
    }

    static func displayGroup(_ group: PodiumGroup) -> DisplayGroup {
        switch group {
        case .level(let id): .level(id)
        case .open: .open
        case .champion: .champion
        }
    }

    private static func rankingGroup(_ group: DisplayGroup) -> RankingGroup {
        switch group {
        case .allLevels: .allLevels
        case .level(let id): .level(id)
        case .open: .open
        case .champion: .champion
        }
    }

    private var emptyStandings: Standings {
        Ranking.standings(
            group: .open, entries: [], runs: [], heats: [], settings: snapshot.settings)
    }
}

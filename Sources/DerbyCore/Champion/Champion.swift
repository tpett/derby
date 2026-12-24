public struct Finalist: Sendable, Hashable {
    public var entry: EntryID
    public var level: LevelID
    public var place: Int

    public init(entry: EntryID, level: LevelID, place: Int) {
        self.entry = entry
        self.level = level
        self.place = place
    }
}

public enum UnsettledReason: Sendable, Hashable, CaseIterable {
    /// A scheduled car still lacks a counting run in some lane.
    case unfinished
    /// A voided main heat has runs from this level's cars.
    case voided
    /// A tie, not settled by a current run-off, spans the finalist cut.
    case tied
}

public struct UnsettledLevel: Sendable, Hashable {
    public var level: LevelID
    public var reasons: [UnsettledReason]

    public init(level: LevelID, reasons: [UnsettledReason]) {
        self.level = level
        self.reasons = reasons
    }
}

public struct FinalistSelection: Sendable, Hashable {
    public var finalists: [Finalist]
    public var unsettled: [UnsettledLevel]
    public var levelsWithoutFinalists: [LevelID]

    public init(
        finalists: [Finalist], unsettled: [UnsettledLevel], levelsWithoutFinalists: [LevelID]
    ) {
        self.finalists = finalists
        self.unsettled = unsettled
        self.levelsWithoutFinalists = levelsWithoutFinalists
    }

    public var finalistCount: Int { finalists.count }
    public var needsConfirmation: Bool { !unsettled.isEmpty }
    public var isSmallFinal: Bool { !levelsWithoutFinalists.isEmpty }
}

/// How a built champion race no longer matches who should be racing it.
public struct FinalistChange: Sendable, Hashable {
    /// Finalists today who are not in the built race.
    public var added: [EntryID]
    /// Cars in the built race who are no longer finalists.
    public var removed: [EntryID]

    public init(added: [EntryID], removed: [EntryID]) {
        self.added = added
        self.removed = removed
    }
}

public enum Champion {
    public static let groupKey = "champion"
    /// The champion race has a top-three podium, so a tie for any of those places needs a run-off.
    public static let podiumPlaces = 3

    /// Each finalist races every lane once, so a race has as many heats as cars, or lanes if more.
    public static func heatCount(finalists: Int, laneCount: Int) -> Int {
        finalists == 0 ? 0 : max(finalists, laneCount)
    }

    public static func finalistChange(
        entrants: Set<EntryID>, selection: FinalistSelection
    ) -> FinalistChange? {
        let wanted = Set(selection.finalists.map(\.entry))
        guard wanted != entrants else { return nil }
        return FinalistChange(
            added: wanted.subtracting(entrants).sorted(),
            removed: entrants.subtracting(wanted).sorted())
    }

    /// Every car sharing a place at or inside the cut is a finalist, so a tie across the cut
    /// sends more cars than `finalistsPerLevel` until a run-off settles it.
    public static func finalists(
        entries: [Entry], levels: [Level], runs: [Run], heats: [Heat],
        lineups: [HeatLineup] = [], runOffs: [RunOffRound] = [], settings: Settings
    ) -> FinalistSelection {
        let cut = settings.finalistsPerLevel
        let voidedMain = lineups.filter {
            $0.heat.stage == .main && $0.heat.counts && $0.heat.status == .voided
        }
        let seated = Set(voidedMain.flatMap { $0.lanes.compactMap { $0 } })
        let participating = Set(
            entries.filter { $0.isSchedulable(weightLimit: settings.weightLimit) }.map(\.id))

        var finalists: [Finalist] = []
        var unsettled: [UnsettledLevel] = []
        var without: [LevelID] = []

        for level in levels.filter({ $0.enabled && $0.id != nil }).sorted(by: {
            ($0.sortOrder, $0.id!) < ($1.sortOrder, $1.id!)
        }) {
            let id = level.id!
            let standings = Ranking.standings(
                group: .level(id), entries: entries, runs: runs, heats: heats,
                runOffs: runOffs, settings: settings)
            let rows = standings.rows.sorted { ($0.place, $0.entry) < ($1.place, $1.entry) }
            let selected = rows.filter { $0.place <= cut && $0.score.hasFinishedRun }
            finalists += selected.map { Finalist(entry: $0.entry, level: id, place: $0.place) }
            if selected.isEmpty { without.append(id) }

            let members = entries.filter { $0.levelID == id && $0.class == .official }.map(\.id)
            var reasons: [UnsettledReason] = []
            if rows.contains(where: { $0.isProvisional && participating.contains($0.entry) }) {
                reasons.append(.unfinished)
            }
            if members.contains(where: seated.contains) { reasons.append(.voided) }
            if !standings.awardTies.isEmpty || spansCut(rows, cut: cut) { reasons.append(.tied) }
            if !reasons.isEmpty { unsettled.append(UnsettledLevel(level: id, reasons: reasons)) }
        }
        return FinalistSelection(
            finalists: finalists, unsettled: unsettled, levelsWithoutFinalists: without)
    }

    public static func plan(
        finalists: [Finalist], laneCount: Int, seed: UInt64, firstSequence: Int = 1
    ) throws -> [PlannedHeat] {
        guard (2...4).contains(laneCount) else { throw PlanError.unsupportedLaneCount(laneCount) }
        let ids = finalists.map(\.entry).sorted()
        for (a, b) in zip(ids, ids.dropFirst()) where a == b {
            throw PlanError.duplicateEntryID(a)
        }
        guard !ids.isEmpty else { return [] }
        let schedule = RotationSchedule.build(
            carCount: ids.count, laneCount: laneCount, seed: seed)
        return schedule.heats.enumerated().map { offset, lineup in
            PlannedHeat(
                groupKey: groupKey, stage: .champion, kind: .scheduled,
                sequence: firstSequence + offset, counts: true,
                lanes: lineup.map { $0.map { ids[$0] } })
        }
    }

    private static func spansCut(_ rows: [RankedCar], cut: Int) -> Bool {
        let settled = rows.filter { !$0.isProvisional }
        let sizes = Dictionary(grouping: settled, by: \.place).mapValues(\.count)
        return sizes.contains { place, size in
            size > 1 && place <= cut && place + size - 1 > cut
        }
    }
}

extension CarScore {
    fileprivate var hasFinishedRun: Bool {
        switch state {
        case .complete: true
        case .incomplete(_, let average), .provisional(_, let average): average != nil
        }
    }
}

public enum PlanError: Error, Equatable, Sendable {
    case unsupportedLaneCount(Int)
    case duplicateEntryID(EntryID)
}

public struct PlannedHeat: Equatable, Sendable {
    public var groupKey: String
    public var stage: HeatStage
    public var kind: HeatKind
    public var sequence: Int
    public var counts: Bool
    /// `lanes[0]` is lane 1. Empty lanes are nil.
    public var lanes: [EntryID?]

    public init(
        groupKey: String, stage: HeatStage, kind: HeatKind, sequence: Int, counts: Bool,
        lanes: [EntryID?]
    ) {
        self.groupKey = groupKey
        self.stage = stage
        self.kind = kind
        self.sequence = sequence
        self.counts = counts
        self.lanes = lanes
    }
}

public struct PlanGroup: Equatable, Sendable {
    /// `level-<id>`, `official` (mixed levels) or `open`.
    public var key: String
    /// Ascending by id; rotation car index `i` is `entries[i]`.
    public var entries: [EntryID]
    public var schedule: RotationSchedule
}

public struct ExcludedEntry: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case status(StatusChip)
        case openClassDisabled
        case noRacingLevel
    }

    public var entryID: EntryID
    public var reason: Reason
}

public struct PlanSummary: Equatable, Sendable {
    public var totalHeats: Int
    public var excluded: [ExcludedEntry]
    public var overridden: [EntryID]
}

public struct HeatPlan: Equatable, Sendable {
    public var seed: UInt64
    public var groups: [PlanGroup]
    public var heats: [PlannedHeat]
    public var excluded: [ExcludedEntry]
    /// Scheduled only because the operator overrode; the caller logs these.
    public var overridden: [EntryID]

    public static func build(
        entries: [Entry], levels: [Level], settings: Settings, seed: UInt64
    ) throws -> HeatPlan {
        let parts = try partition(entries: entries, levels: levels, settings: settings)
        let members = parts.members
        var groups: [PlanGroup] = []
        var heats: [PlannedHeat] = []
        for member in members where !member.entries.isEmpty {
            let ids = member.entries.map(\.id)
            let schedule = RotationSchedule.build(
                carCount: ids.count, laneCount: settings.laneCount, seed: seed)
            groups.append(PlanGroup(key: member.key, entries: ids, schedule: schedule))
            for lineup in schedule.heats {
                heats.append(
                    PlannedHeat(
                        groupKey: member.key, stage: .main, kind: .scheduled,
                        sequence: heats.count + 1, counts: true,
                        lanes: lineup.map { $0.map { ids[$0] } }))
            }
        }

        return HeatPlan(
            seed: seed, groups: groups, heats: heats, excluded: parts.excluded,
            overridden: parts.overridden)
    }

    private struct Partition {
        var members: [(key: String, entries: [Entry])]
        var excluded: [ExcludedEntry]
        var overridden: [EntryID]
    }

    private static func partition(entries: [Entry], levels: [Level], settings: Settings) throws
        -> Partition
    {
        try validate(laneCount: settings.laneCount)
        var seen = Set<EntryID>()
        for entry in entries where !seen.insert(entry.id).inserted {
            throw PlanError.duplicateEntryID(entry.id)
        }
        let racingLevels = levels.filter { $0.enabled && $0.id != nil }
            .sorted { $0.sortOrder < $1.sortOrder }
        let racingLevelIDs = Set(racingLevels.compactMap(\.id))

        var official: [Entry] = []
        var open: [Entry] = []
        var excluded: [ExcludedEntry] = []
        var overridden: [EntryID] = []

        func noteOverride(_ entry: Entry) {
            if entry.schedulingEligibility(weightLimit: settings.weightLimit) == .overridden {
                overridden.append(entry.id)
            }
        }

        for entry in entries.sorted(by: { $0.id < $1.id }) {
            switch entry.schedulingEligibility(weightLimit: settings.weightLimit) {
            case .ineligible:
                excluded.append(
                    ExcludedEntry(
                        entryID: entry.id,
                        reason: .status(entry.statusChip(weightLimit: settings.weightLimit))))
                continue
            case .overridden, .eligible: break
            }
            switch entry.class {
            case .open:
                if settings.openClassEnabled {
                    open.append(entry)
                    noteOverride(entry)
                } else {
                    excluded.append(ExcludedEntry(entryID: entry.id, reason: .openClassDisabled))
                }
            case .official:
                if let level = entry.levelID, racingLevelIDs.contains(level) {
                    official.append(entry)
                    noteOverride(entry)
                } else {
                    excluded.append(ExcludedEntry(entryID: entry.id, reason: .noRacingLevel))
                }
            }
        }

        var members: [(key: String, entries: [Entry])] = []
        switch settings.grouping {
        case .mixed:
            members.append(("official", official))
        case .separate:
            for level in racingLevels {
                guard let id = level.id else { continue }
                members.append(("level-\(id.rawValue)", official.filter { $0.levelID == id }))
            }
        }
        members.append(("open", open))
        excluded.sort { $0.entryID < $1.entryID }
        return Partition(members: members, excluded: excluded, overridden: overridden)
    }

    public static func summarize(entries: [Entry], levels: [Level], settings: Settings) throws
        -> PlanSummary
    {
        let parts = try partition(entries: entries, levels: levels, settings: settings)
        return PlanSummary(
            totalHeats: parts.members.filter { !$0.entries.isEmpty }
                .reduce(0) { $0 + max($1.entries.count, settings.laneCount) },
            excluded: parts.excluded, overridden: parts.overridden)
    }

    public static func canRebuild(heats: [Heat]) -> Bool {
        !heats.contains { $0.hasAcceptedRuns }
    }

    public static func makeUpHeats(
        for entry: EntryID, groupKey: String, laneCount: Int, countedLanes: Set<Int>,
        firstSequence: Int
    ) throws -> [PlannedHeat] {
        try validate(laneCount: laneCount)
        let missing = (1...laneCount).filter { !countedLanes.contains($0) }
        return missing.enumerated().map { offset, lane in
            var lanes = [EntryID?](repeating: nil, count: laneCount)
            lanes[lane - 1] = entry
            return PlannedHeat(
                groupKey: groupKey, stage: .main, kind: .oneOff, sequence: firstSequence + offset,
                counts: true, lanes: lanes)
        }
    }

    private static func validate(laneCount: Int) throws {
        guard (2...4).contains(laneCount) else { throw PlanError.unsupportedLaneCount(laneCount) }
    }
}

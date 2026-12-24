public struct HeatLineup: Sendable, Hashable {
    public var heat: Heat
    public var groupKey: String
    /// `lanes[0]` is lane 1. An empty lane is nil.
    public var lanes: [EntryID?]

    public init(heat: Heat, groupKey: String, lanes: [EntryID?]) {
        self.heat = heat
        self.groupKey = groupKey
        self.lanes = lanes
    }
}

public enum CorrectionError: Error, Equatable, Sendable {
    case notRerunnable(HeatStatus)
    case noResultToReview(HeatStatus)
    case emptyLineup
    case swapNotAllowed(HeatStatus)
    case carNotInHeat(EntryID)
    case noCarInLane(Int)
    case invalidLanes(Int, Int)
}

public enum RerunPlan: Equatable, Sendable {
    /// Armed or Running back to Staged; unaccepted results stay in history and do not count.
    case abort(heatID: Int)
    /// Staged with a pending result: clear it, the heat stays Staged.
    case discardPending(heatID: Int)
    case oneOff(PlannedHeat)
}

public struct RunPrompt: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case rerunHeat(RerunPlan)
        /// `rerun` is nil when no other car remains.
        case removeCarAndRerunOthers(remove: EntryID, rerun: PlannedHeat?)
        case removeCar
    }

    public var lane: Int
    public var entry: EntryID
    public var action: Action
}

public struct RunReassignment: Equatable, Sendable {
    public var heatID: Int
    public var attempt: Int
    public var lane: Int
    public var from: EntryID
    public var to: EntryID
}

public struct MakeUpNeed: Equatable, Sendable {
    public var entry: EntryID
    public var lanes: [Int]

    public init(entry: EntryID, lanes: [Int]) {
        self.entry = entry
        self.lanes = lanes
    }
}

public struct LaneSwapPlan: Equatable, Sendable {
    public var lanes: [EntryID?]
    public var reassignments: [RunReassignment]
    public var needsMakeUp: [MakeUpNeed]
}

public struct LaneRef: Equatable, Sendable {
    public var heatID: Int
    public var lane: Int
}

public struct ReinstatePlan: Equatable, Sendable {
    public var refilledLanes: [LaneRef]
    public var makeUps: [PlannedHeat]

    public init(refilledLanes: [LaneRef], makeUps: [PlannedHeat]) {
        self.refilledLanes = refilledLanes
        self.makeUps = makeUps
    }
}

public enum Corrections {
    public static func rerunHeat(_ source: HeatLineup, sequence: Int) throws -> RerunPlan {
        try validateLaneCount(source)
        switch source.heat.status {
        case .staged where source.heat.pending != nil:
            return .discardPending(heatID: source.heat.id)
        case .armed, .running:
            return .abort(heatID: source.heat.id)
        case .done:
            guard source.lanes.contains(where: { $0 != nil }) else {
                throw CorrectionError.emptyLineup
            }
            return .oneOff(oneOff(from: source, lanes: source.lanes, sequence: sequence))
        case .staged, .queued, .voided:
            throw CorrectionError.notRerunnable(source.heat.status)
        }
    }

    public static func rerunCar(
        _ entry: EntryID, in source: HeatLineup, sequence: Int
    ) throws -> PlannedHeat {
        try validateLaneCount(source)
        guard source.heat.status == .done else {
            throw CorrectionError.notRerunnable(source.heat.status)
        }
        guard source.lanes.contains(entry) else { throw CorrectionError.carNotInHeat(entry) }
        return oneOff(from: source, lanes: source.lanes.map { $0 == entry ? entry : nil }, sequence: sequence)
    }

    public static func swapBeforeRun(_ source: HeatLineup, _ a: Int, _ b: Int) throws -> [EntryID?] {
        try validateLaneCount(source)
        guard source.heat.status == .queued || source.heat.status == .staged else {
            throw CorrectionError.swapNotAllowed(source.heat.status)
        }
        try validateSwap(a, b, laneCount: source.lanes.count)
        var lanes = source.lanes
        lanes.swapAt(a - 1, b - 1)
        return lanes
    }

    public static func swapAfterRun(
        _ source: HeatLineup, _ a: Int, _ b: Int, runs: [Run], heats: [Heat]
    ) throws -> LaneSwapPlan {
        try validateLaneCount(source)
        guard source.heat.status == .done else {
            throw CorrectionError.swapNotAllowed(source.heat.status)
        }
        try validateSwap(a, b, laneCount: source.lanes.count)
        guard let carA = source.lanes[a - 1] else { throw CorrectionError.noCarInLane(a) }
        guard let carB = source.lanes[b - 1] else { throw CorrectionError.noCarInLane(b) }

        var lanes = source.lanes
        lanes.swapAt(a - 1, b - 1)

        let target = [a: (from: carA, to: carB), b: (from: carB, to: carA)]
        var reassignments: [RunReassignment] = []
        var moved: [Run] = []
        for run in runs {
            guard run.heatID == source.heat.id, let move = target[run.lane],
                run.entryID == move.from
            else {
                moved.append(run)
                continue
            }
            reassignments.append(
                RunReassignment(
                    heatID: run.heatID, attempt: run.attempt, lane: run.lane, from: move.from,
                    to: move.to))
            var changed = run
            changed.entryID = move.to
            moved.append(changed)
        }
        reassignments.sort { ($0.lane, $0.attempt) < ($1.lane, $1.attempt) }

        var needs: [MakeUpNeed] = []
        if source.heat.counts, source.heat.stage == .main {
            needs = [carA, carB].sorted().compactMap {
                makeUpNeed(for: $0, lanes: [a, b], runs: moved, heats: heats)
            }
        }
        return LaneSwapPlan(lanes: lanes, reassignments: reassignments, needsMakeUp: needs)
    }

    /// Flags a car left with two runs in one of `lanes` and none in another.
    public static func makeUpNeed(
        for entry: EntryID, lanes: [Int], runs: [Run], heats: [Heat]
    ) -> MakeUpNeed? {
        let eligible = Set(
            heats.filter { $0.counts && $0.status != .voided && $0.stage == .main }.map(\.id))
        let own = runs.filter {
            $0.entryID == entry && $0.acceptedAt != nil && eligible.contains($0.heatID)
        }
        let ordered = lanes.sorted()
        let perLane = ordered.map { lane in Set(own.filter { $0.lane == lane }.map(\.heatID)).count }
        let missing = zip(ordered, perLane).filter { $0.1 == 0 }.map(\.0)
        guard !missing.isEmpty, perLane.contains(where: { $0 >= 2 }) else { return nil }
        return MakeUpNeed(entry: entry, lanes: missing)
    }

    /// `history` holds every earlier run, replaced or not, and excludes the result under review.
    public static func prompts(
        for source: HeatLineup, result: [LaneResult], history: [Run], sequence: Int
    ) throws -> [RunPrompt] {
        try validateLaneCount(source)
        guard [.staged, .armed, .running, .done].contains(source.heat.status) else {
            throw CorrectionError.noResultToReview(source.heat.status)
        }
        var prompts: [RunPrompt] = []
        for lane in result.sorted(by: { $0.lane < $1.lane }) {
            guard lane.outcome == .jumpedRail || lane.outcome == .disabled else { continue }
            guard source.lanes.indices.contains(lane.lane - 1), let entry = source.lanes[lane.lane - 1]
            else { throw CorrectionError.noCarInLane(lane.lane) }

            let action: RunPrompt.Action
            if lane.outcome == .disabled {
                action = .removeCar
            } else if Scoring.jumpedRailCount(entry: entry, runs: history) == 0 {
                action = .rerunHeat(try rerunHeat(source, sequence: sequence))
            } else {
                action = .removeCarAndRerunOthers(
                    remove: entry, rerun: rerunOthers(without: entry, in: source, sequence: sequence))
            }
            prompts.append(RunPrompt(lane: lane.lane, entry: entry, action: action))
        }
        return prompts
    }

    public static func groupKey(for entry: Entry, grouping: Grouping) -> String? {
        switch entry.class {
        case .open: return "open"
        case .official:
            switch grouping {
            case .mixed: return "official"
            case .separate: return entry.levelID.map { "level-\($0.rawValue)" }
            }
        }
    }

    public static func makeUps(
        for entry: EntryID, groupKey: String, laneCount: Int, runs: [Run], lineups: [HeatLineup],
        firstSequence: Int
    ) throws -> [PlannedHeat] {
        try HeatPlan.makeUpHeats(
            for: entry, groupKey: groupKey, laneCount: laneCount,
            countedLanes: countedLanes(
                entry, runs: runs, lineups: lineups,
                covering: [.queued, .staged, .armed, .running]),
            firstSequence: firstSequence)
    }

    public static func reinstate(
        _ entry: EntryID, groupKey: String, laneCount: Int, runs: [Run], lineups: [HeatLineup],
        firstSequence: Int
    ) throws -> ReinstatePlan {
        let upcoming: Set<HeatStatus> = [.queued, .staged]
        let refilled = lineups.filter { upcoming.contains($0.heat.status) }
            .sorted { $0.heat.sequence < $1.heat.sequence }
            .flatMap { lineup in
                lineup.lanes.indices.filter { lineup.lanes[$0] == entry }
                    .map { LaneRef(heatID: lineup.heat.id, lane: $0 + 1) }
            }
        let makeUps = try HeatPlan.makeUpHeats(
            for: entry, groupKey: groupKey, laneCount: laneCount,
            countedLanes: countedLanes(entry, runs: runs, lineups: lineups, covering: upcoming),
            firstSequence: firstSequence)
        return ReinstatePlan(refilledLanes: refilled, makeUps: makeUps)
    }

    private static func oneOff(
        from source: HeatLineup, lanes: [EntryID?], sequence: Int
    ) -> PlannedHeat {
        PlannedHeat(
            groupKey: source.groupKey, stage: source.heat.stage, kind: .oneOff,
            sequence: sequence, counts: source.heat.counts, lanes: lanes)
    }

    private static func rerunOthers(
        without entry: EntryID, in source: HeatLineup, sequence: Int
    ) -> PlannedHeat? {
        let lanes = source.lanes.map { $0 == entry ? nil : $0 }
        guard lanes.contains(where: { $0 != nil }) else { return nil }
        return oneOff(from: source, lanes: lanes, sequence: sequence)
    }

    private static func validateLaneCount(_ source: HeatLineup) throws {
        guard (2...4).contains(source.lanes.count) else {
            throw PlanError.unsupportedLaneCount(source.lanes.count)
        }
    }

    private static func validateSwap(_ a: Int, _ b: Int, laneCount: Int) throws {
        guard a != b, (1...laneCount).contains(a), (1...laneCount).contains(b) else {
            throw CorrectionError.invalidLanes(a, b)
        }
    }

    private static func countedLanes(
        _ entry: EntryID, runs: [Run], lineups: [HeatLineup], covering: Set<HeatStatus>
    ) -> Set<Int> {
        let counting = Scoring.countingRuns(
            runs: runs.filter { $0.entryID == entry }, heats: lineups.map(\.heat))
        var lanes = Set(counting.keys.map(\.lane))
        for lineup in lineups
        where lineup.heat.counts && lineup.heat.stage == .main && covering.contains(lineup.heat.status) {
            for index in lineup.lanes.indices where lineup.lanes[index] == entry {
                lanes.insert(index + 1)
            }
        }
        return lanes
    }
}

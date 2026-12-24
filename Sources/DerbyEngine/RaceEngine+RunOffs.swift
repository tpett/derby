import DerbyCore
import DerbyStore

public enum RunOffLanes: Sendable, Equatable {
    /// A seeded draw; with no seed the engine picks one. The seed is stored and audited.
    case randomDraw(seed: UInt64?)
    /// The Race Judge's own lanes, one array of slots per heat.
    case judgeChoice([[RunOffLaneSlot]])
}

public struct RunOffBuild: Sendable, Equatable {
    public var roundID: Int64
    public var heatIDs: [Int]
    public var method: LaneAssignmentMethod
    public var seed: UInt64?
    public var heats: [RunOffHeatPlan]
}

extension RaceEngine {
    @discardableResult
    public func buildRunOff(
        for tie: RunOffTie, lanes: RunOffLanes = .randomDraw(seed: nil)
    ) throws -> RunOffBuild {
        try execute("build-run-off") { tx in
            let current = try Self.currentTies(in: tx)
            guard let live = current.first(where: { $0.group == tie.group && $0.entries == tie.entries })
            else { throw EngineError.runOffTieNotCurrent }
            if let open = live.openRound {
                throw EngineError.runOffAlreadyBuilt(heatIDs: open.heatIDs.sorted())
            }

            let settings = try tx.settingsRecord().settings
            let plan: RunOffPlan
            let drawSeed: UInt64?
            let reason: String
            do {
                switch lanes {
                case .randomDraw(let requested):
                    let seed = requested ?? UInt64.random(in: .min ... .max)
                    plan = try RunOffPlanner.draw(
                        tied: live.entries, laneCount: settings.laneCount, seed: seed)
                    drawSeed = seed
                    reason = "Random lane draw, seed \(seed)"
                case .judgeChoice(let heats):
                    plan = try RunOffPlanner.judgeChoice(
                        tied: live.entries, laneCount: settings.laneCount, heats: heats)
                    drawSeed = nil
                    reason = "Race Judge's lane choice"
                }
            } catch let error as RunOffPlanError {
                throw EngineError.runOffPlanRefused(error)
            }

            let entries = try tx.entryRecords().map(Entry.init(record:))
            let first = entries.first { $0.id == live.entries[0] }!
            let isChampion = live.group == .champion
            let groupKey =
                isChampion
                ? Champion.groupKey
                : Corrections.groupKey(for: first, grouping: settings.grouping) ?? "official"
            var sequence = try Self.makeRoomForNextHeat(in: tx, count: plan.heats.count)

            var round = RunOffRoundRecord(method: plan.method, seed: drawSeed, createdAt: tx.at)
            let roundID = try tx.insert(&round, reason: reason)
            for car in plan.tied.sorted() {
                try tx.insertRunOffEntry(RunOffRoundEntryRecord(roundID: roundID, entryID: car.rawValue))
            }
            var heatIDs: [Int] = []
            for heat in plan.heats {
                var lanesRow = [EntryID?](repeating: nil, count: settings.laneCount)
                for slot in heat.slots { lanesRow[slot.lane - 1] = slot.entry }
                let id = try Self.insert(
                    PlannedHeat(
                        groupKey: groupKey, stage: isChampion ? .championRunoff : .runoff,
                        kind: .oneOff, sequence: sequence,
                        counts: false, lanes: lanesRow),
                    sequence: sequence, scheduleID: nil, in: tx)
                try tx.insertRunOffHeat(RunOffRoundHeatRecord(roundID: roundID, heatID: id))
                heatIDs.append(Int(id))
                sequence += 1
            }
            return RunOffBuild(
                roundID: roundID, heatIDs: heatIDs, method: plan.method, seed: drawSeed,
                heats: plan.heats)
        }
    }

    /// A re-run of a run-off heat belongs to the same round, so its result replaces the old one.
    nonisolated static func joinRunOffRound(
        of source: Int, heat id: Int, in tx: AuditTransaction
    ) throws {
        guard let link = try tx.runOffRoundHeat(heat: Int64(source)) else { return }
        try tx.insertRunOffHeat(RunOffRoundHeatRecord(roundID: link.roundID, heatID: Int64(id)))
    }

    private nonisolated static func currentTies(in tx: AuditTransaction) throws -> [RunOffTie] {
        let heatRecords = try tx.heatRecords()
        let heats = heatRecords.map(Heat.init(record:))
        let champion = ChampionFacts.entrants(heats: heatRecords, lanes: try tx.heatLaneRecords())
        return RunOffReport.make(
            levels: try tx.levelRecords().map(Level.init(record:)),
            entries: try tx.entryRecords().map(Entry.init(record:)),
            runs: try tx.runRecords().map(Run.init(record:)), heats: heats,
            rounds: try tx.runOffRounds().map(\.round), champion: champion,
            settings: try tx.settingsRecord().settings
        ).ties
    }
}

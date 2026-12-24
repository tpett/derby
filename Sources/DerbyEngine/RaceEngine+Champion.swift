import DerbyCore
import DerbyStore

extension RaceEngine {
    /// Builds the champion heats, or returns a proposal when a level is unsettled or an earlier
    /// race exists. A rebuild deletes the old unraced heats and voids the raced ones.
    public func buildChampionRace(seed: UInt64? = nil) throws -> ChampionBuildResult {
        let seed = seed ?? UInt64.random(in: .min ... .max)
        return try execute("build-champion-race") { tx in
            let prepared = try Self.prepareChampion(in: tx)
            if prepared.selection.needsConfirmation || prepared.replacesLiveRace {
                return .needsConfirmation(
                    ChampionProposal(
                        selection: prepared.selection, seed: seed,
                        replaces: prepared.existing.map { Int($0.id!) },
                        racedHeatIDs: prepared.racedIDs.sorted().map(Int.init),
                        voidedHeatIDs: prepared.existing.filter { $0.status == .voided }
                            .map { Int($0.id!) },
                        laneCount: prepared.facts.settings.laneCount))
            }
            return .built(try Self.writeChampion(prepared, seed: seed, in: tx))
        }
    }

    @discardableResult
    public func confirm(_ proposal: ChampionProposal) throws -> ChampionBuild {
        try execute("build-champion-race") { tx in
            let prepared = try Self.prepareChampion(in: tx)
            guard prepared.selection == proposal.selection,
                prepared.existing.map({ Int($0.id!) }) == proposal.replaces,
                prepared.racedIDs.sorted().map(Int.init) == proposal.racedHeatIDs,
                prepared.facts.settings.laneCount == proposal.laneCount
            else { throw EngineError.staleProposal }
            return try Self.writeChampion(prepared, seed: proposal.seed, in: tx)
        }
    }

    private struct PreparedChampion {
        var facts: ChampionFacts
        var selection: FinalistSelection
        var existing: [HeatRecord]
        var racedIDs: Set<Int64>

        var replacesLiveRace: Bool { existing.contains { $0.status != .voided } }
    }

    private nonisolated static func prepareChampion(in tx: AuditTransaction) throws
        -> PreparedChampion
    {
        let facts = try ChampionFacts.load(in: tx)
        guard facts.settings.championEnabled else { throw EngineError.championDisabled }
        let existing = facts.heats.filter { $0.stage == .champion }
        let raced = Set(facts.runs.filter { $0.acceptedAt != nil }.map(\.heatID))
        if let active = existing.first(where: { $0.status.isActive }) {
            throw EngineError.heatInProgress(heatID: Int(active.id!))
        }
        let selection = facts.selection(lineups: facts.lineups)
        guard !selection.finalists.isEmpty else { throw EngineError.championHasNoFinalists }
        return PreparedChampion(
            facts: facts, selection: selection, existing: existing,
            racedIDs: Set(existing.compactMap(\.id)).intersection(raced))
    }

    private nonisolated static func writeChampion(
        _ prepared: PreparedChampion, seed: UInt64, in tx: AuditTransaction
    ) throws -> ChampionBuild {
        let unraced = prepared.existing.filter { !prepared.racedIDs.contains($0.id!) }
        try deleteHeats(unraced, in: tx)
        var voided: [Int] = []
        for var heat in prepared.existing where prepared.racedIDs.contains(heat.id!) {
            guard heat.status != .voided else { continue }
            let old = heat.status
            heat.status = .voided
            try tx.update(
                heat,
                changes: [FieldChange(field: "status", old: old.rawValue, new: "voided")],
                reason: nil)
            voided.append(Int(heat.id!))
        }
        let first = (prepared.facts.heats.map(\.sequence).max() ?? 0) + 1
        let plan: [PlannedHeat]
        do {
            plan = try Champion.plan(
                finalists: prepared.selection.finalists,
                laneCount: prepared.facts.settings.laneCount, seed: seed, firstSequence: first)
        } catch PlanError.unsupportedLaneCount {
            throw EngineError.invalidSetting(.laneCount)
        }
        let reason = "Champion race, \(prepared.selection.finalistCount) finalists, seed \(seed)"
        var heatIDs: [Int] = []
        for (index, planned) in plan.enumerated() {
            heatIDs.append(
                Int(
                    try insert(
                        planned, sequence: planned.sequence, scheduleID: nil,
                        reason: index == 0 ? reason : nil, in: tx)))
        }
        return ChampionBuild(
            seed: seed, heatIDs: heatIDs, finalists: prepared.selection.finalists,
            replacedHeatIDs: unraced.map { Int($0.id!) }, voidedHeatIDs: voided)
    }
}

import DerbyCore
import DerbyStore

extension RaceEngine {
    nonisolated static let promptCommand = "confirm-run-prompt"

    /// The jumped-rail and Disabled prompts for a heat's pending result, or for its accepted one
    /// while it still counts. Nothing is changed until a proposal is confirmed.
    public func runPrompts(heat id: Int) throws -> [RunPromptProposal] {
        let baseline = try CorrectionBaseline.load(
            heat: id, from: store, laneCount: snapshot.settings.laneCount)
        return try baseline.prompts().map {
            RunPromptProposal(heatID: id, prompt: $0, baseline: baseline)
        }
    }

    /// Applies the prompt in one transaction, and only while the stored state is the one it was
    /// computed from.
    @discardableResult
    public func confirm(_ proposal: RunPromptProposal) throws -> RunPromptOutcome {
        try execute(Self.promptCommand) { tx in
            let baseline = try CorrectionBaseline.load(heat: proposal.heatID, in: tx)
            guard baseline == proposal.baseline, try baseline.prompts().contains(proposal.prompt)
            else { throw EngineError.staleProposal }
            let heat = proposal.heatID
            switch proposal.prompt.action {
            case .rerunHeat(let plan):
                return RunPromptOutcome(
                    removed: nil, rerun: try Self.perform(plan, in: tx, note: CorrectionBaseline.retryNote))
            case .removeCar:
                try Self.removeCar(proposal.prompt.entry, because: "Disabled in heat \(heat)", in: tx)
                return RunPromptOutcome(removed: proposal.prompt.entry, rerun: nil)
            case .removeCarAndRerunOthers(let car, let others):
                try Self.removeCar(car, because: "Second jumped rail in heat \(heat)", in: tx)
                guard let others, let source = baseline.lineup else {
                    return RunPromptOutcome(removed: car, rerun: nil)
                }
                if source.heat.status == .done {
                    let id = try Self.insertNextHeat(others, in: tx)
                    return RunPromptOutcome(removed: car, rerun: .newHeat(id))
                }
                let plan = try Self.planned {
                    try Corrections.rerunHeat(source, sequence: baseline.nextSequence)
                }
                return RunPromptOutcome(
                    removed: car,
                    rerun: try Self.perform(plan, in: tx, note: CorrectionBaseline.retryNote))
            }
        }
    }

    private nonisolated static func removeCar(
        _ id: EntryID, because reason: String, in tx: AuditTransaction
    ) throws {
        let old = try entry(id, in: tx)
        guard old.removedAt == nil else { return }
        var new = old
        new.removedAt = tx.at
        new.removedReason = reason
        try save(old, new, in: tx)
    }
}

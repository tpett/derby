import DerbyCore
import DerbyEngine

struct RunPromptRow: Identifiable, Equatable {
    var id: String
    var heat: Int
    var lane: Int
    var text: String
    var confirmLabel: String
}

extension RaceControlModel {
    private var promptHeat: Int? {
        if let current, hasPendingResult { return current.id }
        guard let lastAccepted,
            snapshot.schedule.heats.first(where: { $0.id == lastAccepted })?.status == .done
        else { return nil }
        return lastAccepted
    }

    func refreshPrompts() {
        guard let heat = promptHeat, let proposals = try? engine.runPrompts(heat: heat) else {
            prompts = []
            promptProposals = [:]
            return
        }
        let entries = entriesByID
        var rows: [RunPromptRow] = []
        var byID: [RunPromptRow.ID: RunPromptProposal] = [:]
        for proposal in proposals {
            let row = Self.row(for: proposal, entries: entries)
            guard !dismissedPrompts.contains(row.id) else { continue }
            rows.append(row)
            byID[row.id] = proposal
        }
        prompts = rows
        promptProposals = byID
    }

    func confirm(_ row: RunPromptRow) {
        guard let proposal = promptProposals[row.id] else { return }
        dismissedPrompts.insert(row.id)
        do {
            _ = try engine.confirm(proposal)
            if row.heat == current?.id { clearDrafts() }
            succeed(row.confirmLabel + ": done.")
        } catch {
            fail(error)
        }
        refreshPrompts()
    }

    func keepAsIs(_ row: RunPromptRow) {
        dismissedPrompts.insert(row.id)
        refreshPrompts()
    }

    private static func row(for proposal: RunPromptProposal, entries: [EntryID: Entry])
        -> RunPromptRow
    {
        let prompt = proposal.prompt
        let car = entries[prompt.entry]?.carNumber.map { "#\($0)" } ?? "No number"
        let lead = "Lane \(prompt.lane), \(car)"
        let text: String
        let label: String
        switch prompt.action {
        case .rerunHeat:
            text = "\(lead): jumped rail. Re-run the heat with the same cars in the same lanes?"
            label = "Re-run heat"
        case .removeCarAndRerunOthers(_, let others):
            text = "\(lead): second jumped rail. Remove the car and re-run the other cars?"
            label = others == nil ? "Remove car" : "Remove car and re-run the others"
        case .removeCar:
            text = "\(lead): Disabled. Remove the car from racing?"
            label = "Remove car"
        }
        return RunPromptRow(
            id: "\(proposal.heatID)-\(prompt.lane)-\(prompt.entry.rawValue)-\(label)",
            heat: proposal.heatID, lane: prompt.lane, text: text, confirmLabel: label)
    }
}

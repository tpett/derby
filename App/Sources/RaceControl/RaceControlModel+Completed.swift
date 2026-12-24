import DerbyCore
import DerbyEngine

extension RaceControlModel {
    var completed: [CompletedHeatRow] {
        CompletedHeats.rows(
            heats: snapshot.schedule.heats, runs: snapshot.runs, entries: entriesByID,
            laneCount: laneCount, name: { name(of: $0).text })
    }

    func isExpanded(heat id: Int) -> Bool {
        expandedHeats.contains(id) || editingHeat == id || swapHeat == id
    }

    func toggleExpanded(heat id: Int) {
        guard editingHeat != id, swapHeat != id else { return }
        if expandedHeats.contains(id) {
            expandedHeats.remove(id)
        } else {
            expandedHeats.insert(id)
        }
    }

    func editDraft(lane: Int) -> LaneDraft { editDrafts[lane] ?? LaneDraft() }

    func editedCells(heat id: Int) -> [CompletedLaneCell] {
        guard let row = completed.first(where: { $0.id == id }) else { return [] }
        return editingHeat == id ? CompletedHeats.preview(row.cells, drafts: editDrafts) : row.cells
    }

    func beginEdit(heat id: Int) {
        guard let row = completed.first(where: { $0.id == id }), row.canEditTimes else {
            fail("Only a completed heat can be edited.")
            return
        }
        editingHeat = id
        editDrafts = Dictionary(
            uniqueKeysWithValues: row.cells.filter(\.hasRun).map { ($0.lane, $0.draft) })
        message = nil
    }

    func setEditTime(lane: Int, _ text: String) {
        editDrafts[lane, default: LaneDraft()].time = text
    }

    func setEditOutcome(lane: Int, _ outcome: LaneOutcome) {
        editDrafts[lane, default: LaneDraft()].outcome = outcome
        if outcome != .finished { editDrafts[lane, default: LaneDraft()].time = "" }
    }

    var editBlocker: String? {
        editDrafts.keys.sorted().lazy.compactMap { lane in
            RaceControlLanes.problem(lane, self.editDrafts[lane]!)
        }.first
    }

    func cancelEdit() {
        editingHeat = nil
        editDrafts = [:]
    }

    func saveEdit() {
        guard let id = editingHeat, let row = completed.first(where: { $0.id == id }) else { return }
        if let blocker = editBlocker {
            fail(blocker)
            return
        }
        let edits = row.cells.filter(\.hasRun).compactMap { cell -> RunEdit? in
            guard let draft = editDrafts[cell.lane], changed(cell, to: draft) else { return nil }
            return RunEdit(lane: cell.lane, time: draft.time, outcome: draft.outcome)
        }
        do {
            if !edits.isEmpty { try engine.editRuns(heat: id, edits: edits) }
            cancelEdit()
            lastAccepted = id
            succeed("Times saved.")
            refreshPrompts()
        } catch {
            fail(error)
        }
    }

    private func changed(_ cell: CompletedLaneCell, to draft: LaneDraft) -> Bool {
        if cell.outcome != draft.outcome { return true }
        return draft.outcome == .finished && RaceTime(parsing: draft.time)?.microseconds != cell.timeUs
    }

    func voidHeat(_ id: Int) {
        apply("Heat voided. Its runs no longer count.") { try engine.voidHeat(id) }
    }

    func restoreHeat(_ id: Int) {
        apply("Heat restored.") { try engine.restoreHeat(id) }
    }

    func rerunCar(_ entry: EntryID, in heat: Int) {
        apply("A one-off re-run for that car was added. Stage it from Up next.") {
            try engine.rerunCar(entry, in: heat)
        }
    }

    func apply(_ success: String, _ body: () throws -> Void) {
        do {
            try body()
            succeed(success)
        } catch {
            fail(error)
        }
    }
}

import DerbyCore
import DerbyEngine

struct MakeUpPrompt: Identifiable, Equatable {
    var entry: EntryID
    var lanes: [Int]
    var text: String

    var id: EntryID { entry }
}

extension RaceControlModel {
    func swapAvailability(for heat: ScheduledHeat) -> String? {
        if isBusy, heat.status.isActive { return Self.arming }
        switch heat.status {
        case .queued, .staged, .done: return nil
        case .armed: return "Disarm the heat before swapping lanes."
        case .running: return "A running heat's lanes cannot be swapped."
        case .voided: return "Restore the heat before swapping its lanes."
        }
    }

    func swapChoices(for heat: ScheduledHeat) -> [Int] {
        if heat.status == .done {
            return heat.lanes.indices.filter { heat.lanes[$0] != nil }.map { $0 + 1 }
        }
        return Array(1...max(laneCount, heat.lanes.count, 1))
    }

    func beginSwap(heat id: Int) {
        guard let heat = snapshot.schedule.heats.first(where: { $0.id == id }) else {
            fail("That heat no longer exists.")
            return
        }
        if let reason = swapAvailability(for: heat) {
            fail(reason)
            return
        }
        swapHeat = id
        swapSelection = []
        pendingSwap = nil
        message = nil
    }

    func toggleSwapLane(_ lane: Int) {
        if let index = swapSelection.firstIndex(of: lane) {
            swapSelection.remove(at: index)
        } else if swapSelection.count == 2 {
            swapSelection = [lane]
        } else {
            swapSelection.append(lane)
        }
        pendingSwap = nil
    }

    var swapBlocker: String? { swapSelection.count == 2 ? nil : "Pick two lanes to swap." }

    func cancelSwap() {
        let resume = swapHeat != nil && swapHeat == current?.id
        swapHeat = nil
        swapSelection = []
        pendingSwap = nil
        if resume { syncPending() }
    }

    private func reconcile(heat: Int, swapped pair: [Int]) {
        rekeyDrafts(heat: heat, swapping: pair[0], pair[1])
        if editingHeat == heat { cancelEdit() }
    }

    func confirmSwap() {
        guard let heat = swapHeat else { return }
        if isBusy, heat == current?.id {
            fail(Self.arming)
            return
        }
        if let blocker = swapBlocker {
            fail(blocker)
            return
        }
        let isCurrent = heat == current?.id
        do {
            if isCurrent { try releaseSavedResult() }
            switch try engine.swapLanes(heat: heat, swapSelection[0], swapSelection[1]) {
            case .applied(let outcome):
                reconcile(heat: heat, swapped: swapSelection)
                cancelSwap()
                makeUpNeeds = outcome.needsMakeUp.map(makeUpPrompt)
                succeed("Lanes swapped.")
            case .needsConfirmation(let proposal):
                pendingSwap = proposal
                message = nil
            }
        } catch {
            fail(error)
            if isCurrent { syncPending() }
        }
    }

    var swapWarningLines: [String] {
        (pendingSwap?.warnings ?? []).map { warning in
            let car = entriesByID[warning.entry]?.carNumber.map { "#\($0)" } ?? "A car"
            switch warning {
            case .missesLane(_, let lane): return "\(car) would miss lane \(lane)."
            case .repeatsLane(_, let lane): return "\(car) would run lane \(lane) more than once."
            }
        }
    }

    func confirmSwapWarnings() {
        guard let proposal = pendingSwap, let heat = swapHeat else { return }
        let pair = swapSelection
        do {
            try engine.confirm(proposal)
            reconcile(heat: heat, swapped: pair)
            cancelSwap()
            succeed("Lanes swapped.")
        } catch EngineError.staleProposal {
            cancelSwap()
            fail("The schedule changed while you were deciding. Swap the lanes again.")
        } catch {
            fail(error)
        }
    }

    func declineSwapWarnings() {
        pendingSwap = nil
        syncPending()
    }

    func scheduleMakeUp(for entry: EntryID) {
        makeUpNeeds.removeAll { $0.entry == entry }
        do {
            let heats = try engine.scheduleMakeUps(for: entry)
            succeed(
                heats.isEmpty
                    ? "That car needs no make-up heats."
                    : "Added \(heats.count) make-up \(heats.count == 1 ? "heat" : "heats").")
        } catch {
            fail(error)
        }
    }

    func dismissMakeUp(for entry: EntryID) { makeUpNeeds.removeAll { $0.entry == entry } }

    private func makeUpPrompt(_ need: MakeUpNeed) -> MakeUpPrompt {
        let car = entriesByID[need.entry]?.carNumber.map { "#\($0)" } ?? "A car"
        let lanes = need.lanes.map(String.init)
        let place = lanes.count == 1 ? "lane \(lanes[0])" : "lanes " + lanes.joined(separator: " and ")
        return MakeUpPrompt(
            entry: need.entry, lanes: need.lanes,
            text: "\(car) needs a make-up run in \(place). Add a counting heat for it?")
    }
}

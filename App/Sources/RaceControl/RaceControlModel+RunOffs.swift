import DerbyCore
import DerbyEngine

struct JudgeSlot: Hashable {
    var heat: Int?
    var lane: Int?
}

struct TieRow: Identifiable, Equatable {
    var tie: RunOffTie
    var title: String
    var place: Int
    var cars: [String]
    var progress: String?
    var buildBlocker: String?

    var id: String {
        "\(title)-\(place)-" + tie.entries.map { String($0.rawValue) }.joined(separator: ",")
    }
}

extension TieRow {
    var draftKey: String { "\(id)-round\(tie.racedRounds)" }
}

extension RaceControlModel {
    var ties: [TieRow] {
        let entries = entriesByID
        return snapshot.runOffs.ties.map { tie in
            TieRow(
                tie: tie, title: title(of: tie.group), place: tie.place,
                cars: tie.entries.map { id in
                    let entry = entries[id]
                    let number = entry?.carNumber.map { "#\($0)" } ?? "No number"
                    return "\(number) \(entry?.racerName ?? "")"
                },
                progress: progress(of: tie),
                buildBlocker: tie.openRound == nil
                    ? nil : "A run-off for these cars is waiting to be raced.")
        }
    }

    func buildRunOff(_ row: TieRow) {
        if let blocker = row.buildBlocker {
            fail(blocker)
            return
        }
        apply("Run-off built. Stage it from Up next.") { try engine.buildRunOff(for: row.tie) }
    }

    func judgeHeatCount(_ row: TieRow) -> Int {
        (row.tie.entries.count + laneCount - 1) / max(laneCount, 1)
    }

    func judgeSlot(_ row: TieRow, _ car: EntryID) -> JudgeSlot {
        judgeSlots[row.draftKey]?[car] ?? JudgeSlot()
    }

    func setJudgeLane(_ row: TieRow, _ car: EntryID, _ lane: Int?) {
        updateJudgeSlot(row, car) { $0.lane = lane }
    }

    func setJudgeHeat(_ row: TieRow, _ car: EntryID, _ heat: Int?) {
        updateJudgeSlot(row, car) { $0.heat = heat }
    }

    private func updateJudgeSlot(_ row: TieRow, _ car: EntryID, _ change: (inout JudgeSlot) -> Void) {
        let current = Set(ties.map(\.draftKey))
        judgeSlots = judgeSlots.filter { current.contains($0.key) }
        var slot = judgeSlot(row, car)
        change(&slot)
        judgeSlots[row.draftKey, default: [:]][car] = slot
    }

    func judgeLanesBlocker(_ row: TieRow) -> String? {
        if let blocker = row.buildBlocker { return blocker }
        let heats = judgeHeatCount(row)
        let slots = row.tie.entries.map { judgeSlot(row, $0) }
        guard slots.allSatisfy({ $0.lane != nil && (heats == 1 || $0.heat != nil) }) else {
            return heats == 1
                ? "Choose a lane for every tied car." : "Choose a heat and a lane for every tied car."
        }
        var seen: [JudgeSlot: Int] = [:]
        for (index, slot) in slots.enumerated() {
            let place = JudgeSlot(heat: slot.heat ?? 1, lane: slot.lane)
            if let first = seen[place] {
                return "Cars \(row.cars[first]) and \(row.cars[index]) share lane "
                    + "\(place.lane ?? 0) in heat \(place.heat ?? 1)."
            }
            seen[place] = index
        }
        return nil
    }

    func buildRunOffWithJudgeLanes(_ row: TieRow) {
        if let blocker = judgeLanesBlocker(row) {
            fail(blocker)
            return
        }
        var heats: [[RunOffLaneSlot]] = Array(repeating: [], count: judgeHeatCount(row))
        for car in row.tie.entries {
            let slot = judgeSlot(row, car)
            heats[(slot.heat ?? 1) - 1].append(RunOffLaneSlot(lane: slot.lane ?? 0, entry: car))
        }
        apply("Run-off built with your lanes. Stage it from Up next.") {
            try engine.buildRunOff(for: row.tie, lanes: .judgeChoice(heats))
        }
        judgeSlots[row.draftKey] = nil
    }

    private func title(of group: RankingGroup) -> String {
        switch group {
        case .level(let id): snapshot.levels.first { $0.id == id }?.name ?? "Level \(id.rawValue)"
        case .open: "Open class"
        case .allLevels: "All levels"
        case .champion: "Champion race"
        }
    }

    private func progress(of tie: RunOffTie) -> String? {
        if tie.openRound != nil { return "Run-off built. Stage it from Up next." }
        if tie.racedRounds > 0 { return "Raced and still tied. Build another run-off." }
        return nil
    }
}

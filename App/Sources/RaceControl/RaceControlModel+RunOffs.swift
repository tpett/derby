import DerbyCore
import DerbyEngine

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

    func judgeLanesBlocker(_ row: TieRow) -> String? {
        row.tie.entries.count > laneCount
            ? "More cars are tied than there are lanes. Use the random draw." : nil
    }

    func buildRunOff(_ row: TieRow, judgeLanes: [EntryID: Int]) {
        if let blocker = row.buildBlocker ?? judgeLanesBlocker(row) {
            fail(blocker)
            return
        }
        let slots = row.tie.entries.compactMap { car in
            judgeLanes[car].map { RunOffLaneSlot(lane: $0, entry: car) }
        }
        guard slots.count == row.tie.entries.count else {
            fail("Choose a lane for every tied car.")
            return
        }
        apply("Run-off built with your lanes. Stage it from Up next.") {
            try engine.buildRunOff(for: row.tie, lanes: .judgeChoice([slots]))
        }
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

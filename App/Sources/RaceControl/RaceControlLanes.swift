import DerbyCore
import DerbyEngine

struct LaneDraft: Equatable {
    var time = ""
    var outcome: LaneOutcome = .finished
}

struct LaneCar: Equatable {
    var number: String
    var racer: String
    var name: String

    /// The car's name is what tells an unnumbered car apart on the track.
    var title: String { name.isEmpty ? number : "\(number) · \(name)" }

    var spokenLabel: String { "\(name.isEmpty ? number : "\(number), \(name)"), racer \(racer)" }
}

struct RaceControlLane: Identifiable, Equatable {
    enum Occupant: Equatable {
        case car(LaneCar)
        case empty
        /// A withdrawn or removed car keeps its lane in the heat but takes no time.
        case absent(reason: String)
    }

    var lane: Int
    var entry: EntryID?
    var occupant: Occupant
    var time: String
    var outcome: LaneOutcome
    var place: Int?
    var problem: String?

    var id: Int { lane }

    var isEditable: Bool {
        if case .car = occupant { true } else { false }
    }
}

enum RaceControlLanes {
    static func rows(
        lineup: [EntryID?], laneCount: Int, entries: [EntryID: Entry],
        pending: [Int: LaneDraft], drafts: [Int: LaneDraft]
    ) -> [RaceControlLane] {
        var rows = (1...max(laneCount, lineup.count, 1)).map { lane -> RaceControlLane in
            let id = lineup.indices.contains(lane - 1) ? lineup[lane - 1] : nil
            let occupant = occupant(of: id.flatMap { entries[$0] })
            guard case .car = occupant else {
                return RaceControlLane(
                    lane: lane, entry: id, occupant: occupant, time: "", outcome: .finished)
            }
            let draft = drafts[lane] ?? pending[lane] ?? LaneDraft()
            return RaceControlLane(
                lane: lane, entry: id, occupant: occupant, time: draft.time,
                outcome: draft.outcome, problem: problem(lane, draft))
        }
        let places = Scoring.places(
            in: rows.compactMap { row in
                guard row.isEditable, row.outcome == .finished,
                    let time = RaceTime(parsing: row.time)
                else { return nil }
                return LaneResult(lane: row.lane, timeUs: time.microseconds, outcome: .finished)
            })
        for index in rows.indices { rows[index].place = places[rows[index].lane] }
        return rows
    }

    static func acceptBlocker(_ rows: [RaceControlLane]) -> String? {
        let cars = rows.filter(\.isEditable)
        if cars.isEmpty { return "No car is in this heat." }
        return cars.lazy.compactMap(\.problem).first
    }

    static func typed(_ rows: [RaceControlLane]) -> [TypedLaneResult] {
        rows.filter(\.isEditable).map {
            TypedLaneResult(lane: $0.lane, time: $0.time, outcome: $0.outcome)
        }
    }

    private static func occupant(of entry: Entry?) -> RaceControlLane.Occupant {
        guard let entry else { return .empty }
        if entry.isRemoved { return .absent(reason: "Removed") }
        if entry.isWithdrawn { return .absent(reason: "Withdrawn") }
        return .car(
            LaneCar(
                number: entry.carNumber.map { "#\($0)" } ?? "No number", racer: entry.racerName,
                name: entry.carName.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    static func problem(_ lane: Int, _ draft: LaneDraft) -> String? {
        let blank = draft.time.allSatisfy(\.isWhitespace)
        let fault: LaneResultFault?
        if draft.outcome != .finished {
            fault = blank ? nil : .timeWithUnfinishedOutcome
        } else if blank {
            fault = .missingTime
        } else {
            fault = RaceTime(parsing: draft.time) == nil ? .invalidTime : nil
        }
        return fault.map { SettingsMessages.laneMessage(lane, $0) }
    }
}

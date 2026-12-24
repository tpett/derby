import DerbyCore

enum LaneSlot: Equatable {
    case empty
    case car(EntryID, name: String)
    case problem(String)
}

struct LaneInputs: Equatable {
    static let noCars = "Enter at least one car number."
    static let badNumber = "Enter a car number."
    static let unknownCar = "No car has that number."
    static let withdrawn = "That car is withdrawn."
    static let repeated = "That car is already in this heat."

    let slots: [LaneSlot]

    var lanes: [EntryID?] {
        slots.map { slot in
            if case .car(let id, _) = slot { id } else { nil }
        }
    }

    var blocker: String? {
        for case .problem(let text) in slots { return text }
        return lanes.contains { $0 != nil } ? nil : Self.noCars
    }

    /// A withdrawn car already in the heat being edited keeps its lane, so `keeping` lets it through.
    static func resolve(
        _ texts: [String], roster: [Entry], keeping: Set<EntryID> = [],
        fixed: [Int: EntryID] = [:]
    ) -> LaneInputs {
        var byNumber: [Int: Entry] = [:]
        for entry in roster where !entry.isRemoved {
            if let number = entry.carNumber { byNumber[number] = entry }
        }
        var placed = Set(fixed.values)
        let names = Dictionary(roster.map { ($0.id, $0.racerName) }, uniquingKeysWith: { first, _ in first })
        let slots = texts.enumerated().map { lane, raw -> LaneSlot in
            if let id = fixed[lane] { return .car(id, name: names[id] ?? "") }
            var text = raw.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("#") { text.removeFirst() }
            if text.isEmpty { return .empty }
            guard let number = Int(text), number > 0, text.allSatisfy(\.isNumber) else {
                return .problem(badNumber)
            }
            guard let entry = byNumber[number] else { return .problem(unknownCar) }
            if entry.isWithdrawn, !keeping.contains(entry.id) { return .problem(withdrawn) }
            guard placed.insert(entry.id).inserted else { return .problem(repeated) }
            return .car(entry.id, name: entry.racerName)
        }
        return LaneInputs(slots: slots)
    }
}

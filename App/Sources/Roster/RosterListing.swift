import DerbyCore

struct RosterTiles: Equatable {
    var registered: Int
    var checkedIn: Int
    var passedWeighIn: Int
    var stillToArrive: Int

    init(registered: Int, checkedIn: Int, passedWeighIn: Int, stillToArrive: Int) {
        self.registered = registered
        self.checkedIn = checkedIn
        self.passedWeighIn = passedWeighIn
        self.stillToArrive = stillToArrive
    }

    init(roster: [Entry], weightLimit: Weight) {
        let active = roster.filter { !$0.isWithdrawn && !$0.isRemoved }
        self.init(
            registered: active.count,
            checkedIn: active.filter(\.checkedIn).count,
            passedWeighIn: active.filter {
                $0.checkedIn && ($0.weight?.isWithin(limit: weightLimit) ?? false)
            }.count,
            stillToArrive: active.filter { !$0.checkedIn }.count)
    }
}

enum RosterStatusFilter: CaseIterable, Hashable {
    case all, needsWeighIn, notHere

    var title: String {
        switch self {
        case .all: "All"
        case .needsWeighIn: "Needs weigh-in"
        case .notHere: "Not here"
        }
    }
}

enum RosterLevelFilter: Hashable {
    case all
    case level(LevelID)
}

enum RosterClassFilter: CaseIterable, Hashable {
    case all, official, open

    var title: String {
        switch self {
        case .all: "All classes"
        case .official: "Official"
        case .open: "Open"
        }
    }
}

struct RosterFilter: Equatable {
    var search = ""
    var status: RosterStatusFilter = .all
    var level: RosterLevelFilter = .all
    var racerClass: RosterClassFilter = .all
}

enum RosterRowAction: Equatable {
    case checkIn, weigh, edit

    var title: String {
        switch self {
        case .checkIn: "Check in"
        case .weigh: "Weigh"
        case .edit: "Edit"
        }
    }
}

struct RosterRow: Identifiable, Equatable {
    var id: EntryID
    var carNumber: Int?
    var racerName: String
    var carName: String
    var levelText: String
    var weightText: String
    var chip: StatusChip
    var isOverridden: Bool
    var action: RosterRowAction

    var hasNumber: Bool { carNumber != nil }
    var numberText: String { carNumber.map(String.init) ?? "—" }
    var weightDescription: String { weightText == "—" ? "Not weighed" : "Weight \(weightText)" }
    var numberDescription: String { carNumber.map { "Car \($0)" } ?? "No car number yet" }
}

enum RosterListing {
    static func rows(
        roster: [Entry], levels: [Level], weightLimit: Weight, filter: RosterFilter
    ) -> [RosterRow] {
        let search = filter.search.trimmingCharacters(in: .whitespaces).lowercased()
        let levelNames = Dictionary(
            levels.compactMap { level in level.id.map { ($0, level.name) } },
            uniquingKeysWith: { first, _ in first })
        return
            roster
            .filter { !$0.isRemoved }
            .sorted(by: ordered)
            .compactMap { entry -> RosterRow? in
                let chip = entry.statusChip(weightLimit: weightLimit)
                guard matches(entry, chip: chip, search: search, filter: filter) else {
                    return nil
                }
                return RosterRow(
                    id: entry.id, carNumber: entry.carNumber, racerName: entry.racerName,
                    carName: entry.carName,
                    levelText: levelText(entry, names: levelNames),
                    weightText: entry.weight.map { "\($0.text) oz" } ?? "—",
                    chip: chip,
                    isOverridden: entry.schedulingEligibility(weightLimit: weightLimit) == .overridden,
                    action: action(for: chip))
            }
    }

    private static func ordered(_ a: Entry, _ b: Entry) -> Bool {
        switch (a.carNumber, b.carNumber) {
        case (let x?, let y?): x != y ? x < y : a.id.rawValue < b.id.rawValue
        case (_?, nil): true
        case (nil, _?): false
        case (nil, nil): a.id.rawValue < b.id.rawValue
        }
    }

    private static func matches(
        _ entry: Entry, chip: StatusChip, search: String, filter: RosterFilter
    ) -> Bool {
        switch filter.status {
        case .all: break
        case .needsWeighIn: if chip != .needsWeighIn { return false }
        case .notHere: if chip != .notHere { return false }
        }
        if case .level(let id) = filter.level, entry.levelID != id { return false }
        switch filter.racerClass {
        case .all: break
        case .official: if entry.class != .official { return false }
        case .open: if entry.class != .open { return false }
        }
        guard !search.isEmpty else { return true }
        return entry.racerName.lowercased().contains(search)
            || entry.carName.lowercased().contains(search)
            || (entry.carNumber.map { String($0).contains(search) } ?? false)
    }

    private static func levelText(_ entry: Entry, names: [LevelID: String]) -> String {
        let name = entry.levelID.flatMap { names[$0] }
        switch (name, entry.class) {
        case (let name?, .official): return name
        case (let name?, .open): return "\(name) · Open"
        case (nil, .open): return "Open"
        case (nil, .official): return "—"
        }
    }

    private static func action(for chip: StatusChip) -> RosterRowAction {
        switch chip {
        case .notHere: .checkIn
        case .needsWeighIn: .weigh
        default: .edit
        }
    }
}

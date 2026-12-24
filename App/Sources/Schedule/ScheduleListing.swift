import DerbyCore
import DerbyEngine

struct LaneCell: Equatable {
    var text: String
    var isWithdrawn: Bool
}

struct ScheduleRow: Identifiable, Equatable {
    var id: Int
    var sequence: Int
    var cells: [LaneCell]
    var status: HeatStatus
    var isOneOff: Bool
    var counts: Bool

    var isQueued: Bool { status == .queued }
    var canRestore: Bool { status == .voided }
}

struct ScheduleSection: Identifiable, Equatable {
    var id: String
    var title: String
    var levelID: LevelID?
    var rows: [ScheduleRow]
    var run: Int
    var total: Int
}

struct SectionOrder: Comparable {
    var rank: Int
    var level: Int
    var id: Int

    static func < (a: Self, b: Self) -> Bool {
        (a.rank, a.level, a.id) < (b.rank, b.level, b.id)
    }
}

enum ScheduleListing {
    static func sections(heats: [ScheduledHeat], roster: [Entry], levels: [Level])
        -> [ScheduleSection]
    {
        let entries = Dictionary(roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byKey = Dictionary(
            grouping: heats.filter { $0.stage == .main }, by: \.groupKey)
        let named = Dictionary(
            levels.compactMap { level in level.id.map { ($0, level) } },
            uniquingKeysWith: { first, _ in first })

        let ordered = byKey.keys.sorted { order(of: $0, named) < order(of: $1, named) }
        return ordered.map { key in
            let group = byKey[key]!.sorted { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
            let level = levelID(of: key)
            return ScheduleSection(
                id: key, title: title(of: key, named), levelID: level.flatMap { named[$0] != nil ? $0 : nil },
                rows: group.map { row($0, entries) },
                run: group.filter { $0.status == .done }.count,
                total: group.filter { $0.status != .voided }.count)
        }
    }

    static func championSection(heats: [ScheduledHeat], roster: [Entry]) -> ScheduleSection? {
        let group = heats.filter { $0.stage == .champion }
            .sorted { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
        guard !group.isEmpty else { return nil }
        let entries = Dictionary(roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ScheduleSection(
            id: Champion.groupKey, title: ChampionLabels.race, levelID: nil,
            rows: group.map { row($0, entries) },
            run: group.filter { $0.status == .done }.count,
            total: group.filter { $0.status != .voided }.count)
    }

    private static func row(_ heat: ScheduledHeat, _ entries: [EntryID: Entry]) -> ScheduleRow {
        ScheduleRow(
            id: heat.id, sequence: heat.sequence,
            cells: heat.lanes.map { lane in
                guard let id = lane else { return LaneCell(text: "—", isWithdrawn: false) }
                let entry = entries[id]
                return LaneCell(
                    text: entry?.carNumber.map { "#\($0)" } ?? "No number",
                    isWithdrawn: entry?.isWithdrawn ?? false)
            },
            status: heat.status, isOneOff: heat.kind == .oneOff, counts: heat.counts)
    }

    private static func levelID(of key: String) -> LevelID? {
        guard key.hasPrefix("level-"), let raw = Int64(key.dropFirst("level-".count)) else {
            return nil
        }
        return LevelID(raw)
    }

    private static func order(of key: String, _ levels: [LevelID: Level]) -> SectionOrder {
        if let id = levelID(of: key) {
            return SectionOrder(
                rank: 1, level: levels[id]?.sortOrder ?? Int.max, id: Int(id.rawValue))
        }
        switch key {
        case "official": return SectionOrder(rank: 0, level: 0, id: 0)
        case "open": return SectionOrder(rank: 3, level: 0, id: 0)
        default: return SectionOrder(rank: 2, level: 0, id: 0)
        }
    }

    private static func title(of key: String, _ levels: [LevelID: Level]) -> String {
        if let id = levelID(of: key) { return levels[id]?.name ?? "Level \(id.rawValue)" }
        switch key {
        case "official": return "Official class"
        case "open": return "Open class"
        default: return key.prefix(1).uppercased() + key.dropFirst()
        }
    }
}

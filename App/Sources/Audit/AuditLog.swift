import DerbyStore
import Foundation

struct AuditFormatting: Sendable {
    var timestamp: @Sendable (Timestamp) -> String

    static func standard(timeZone: TimeZone = .current) -> AuditFormatting {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return AuditFormatting(timestamp: { formatter.string(from: $0.date) })
    }
}

struct AuditRow: Hashable, Identifiable, Sendable {
    let id: Int64?
    let target: String
    let field: String?
    let old: String
    let new: String
    let reason: String?
}

struct AuditGroup: Hashable, Identifiable, Sendable {
    let id: String
    let command: String
    let timestamp: String
    let summary: String
    let rows: [AuditRow]
}

enum AuditLog {
    static let missingValue = "—"
    static let emptyValue = "(empty)"

    static func groups(from entries: [AuditEntryRecord], formatting: AuditFormatting) -> [AuditGroup] {
        let byGroup = Dictionary(grouping: entries, by: \.groupID)
        var built: [(sort: GroupSortKey, group: AuditGroup)] = []
        built.reserveCapacity(byGroup.count)
        for (groupID, members) in byGroup {
            let rows = members.sorted { RowSortKey($0) < RowSortKey($1) }
            let latest = members.map(\.at).max() ?? Timestamp(microsecondsSinceEpoch: 0)
            let newestID = members.compactMap(\.id).max()
            let command = rows[0].command
            let group = AuditGroup(
                id: groupID, command: command, timestamp: formatting.timestamp(latest),
                summary: summary(command: command, rows: rows), rows: rows.map(row))
            built.append((GroupSortKey(at: latest, newestID: newestID, groupID: groupID), group))
        }
        built.sort { $1.sort < $0.sort }
        return built.map(\.group)
    }

    private static func summary(command: String, rows: [AuditEntryRecord]) -> String {
        let fields = rows.count { $0.field != nil }
        let records = rows.count - fields
        var parts: [String] = []
        if fields > 0 { parts.append("\(fields) \(fields == 1 ? "field" : "fields") changed") }
        if records > 0 {
            parts.append("\(records) \(records == 1 ? "record" : "records") added or removed")
        }
        return "\(command): \(parts.joined(separator: ", "))"
    }

    private static func row(_ entry: AuditEntryRecord) -> AuditRow {
        AuditRow(
            id: entry.id,
            target: entry.entityID.map { "\(entry.entity) #\($0)" } ?? entry.entity,
            field: entry.field, old: display(entry.old), new: display(entry.new), reason: entry.reason)
    }

    private static func display(_ value: String?) -> String {
        switch value {
        case nil: missingValue
        case "": emptyValue
        case let value?: value
        }
    }
}

private struct GroupSortKey: Comparable {
    let at: Timestamp
    let newestID: Int64?
    let groupID: String

    static func < (a: Self, b: Self) -> Bool {
        if a.at != b.at { return a.at < b.at }
        if a.newestID != b.newestID { return (a.newestID ?? .min) < (b.newestID ?? .min) }
        return a.groupID < b.groupID
    }
}

private struct RowSortKey: Comparable {
    let entry: AuditEntryRecord

    init(_ entry: AuditEntryRecord) { self.entry = entry }

    static func < (a: Self, b: Self) -> Bool {
        let (x, y) = (a.entry, b.entry)
        if x.id != y.id { return optionalLess(x.id, y.id) }
        if x.at != y.at { return x.at < y.at }
        if x.entity != y.entity { return x.entity < y.entity }
        if x.entityID != y.entityID { return optionalLess(x.entityID, y.entityID) }
        if x.field != y.field { return optionalLess(x.field, y.field) }
        if x.old != y.old { return optionalLess(x.old, y.old) }
        if x.new != y.new { return optionalLess(x.new, y.new) }
        return optionalLess(x.reason, y.reason)
    }

    private static func optionalLess<T: Comparable>(_ a: T?, _ b: T?) -> Bool {
        switch (a, b) {
        case (nil, _?): true
        case (_, nil): false
        case (let a?, let b?): a < b
        }
    }
}

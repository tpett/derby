import DerbyCore
import DerbyStore

public struct EntryDetails: Sendable, Equatable {
    public var racerName: String
    public var carName: String
    /// Required for Official cars, optional for Open.
    public var levelID: LevelID?
    public var `class`: RacerClass
    public var bodyType: BodyType

    public init(
        racerName: String, carName: String, levelID: LevelID?, class: RacerClass,
        bodyType: BodyType
    ) {
        self.racerName = racerName
        self.carName = carName
        self.levelID = levelID
        self.class = `class`
        self.bodyType = bodyType
    }
}

extension RaceEngine {
    /// A nil `carNumber` registers the car unnumbered; `assignNumbers` numbers it later.
    @discardableResult
    public func addEntry(_ details: EntryDetails, carNumber: Int?) throws -> EntryID {
        try execute("add-entry") { tx in
            let all = try tx.entryRecords()
            let clean = try Self.validated(details, replacing: nil, in: tx)
            if let carNumber { try Self.requireFree(carNumber, among: all, except: nil) }
            var record = EntryRecord(
                racerName: clean.racerName, carName: clean.carName, carNumber: carNumber,
                levelID: clean.levelID, class: clean.class, bodyType: clean.bodyType)
            return EntryID(try tx.insert(&record))
        }
    }

    /// A nil `carNumber` keeps the stored number. Removed cars can still be corrected. Returns the
    /// make-up heats a change of level or class created for the lanes the car still needs.
    @discardableResult
    public func editEntry(_ id: EntryID, _ details: EntryDetails, carNumber: Int? = nil) throws
        -> [Int]
    {
        try execute("edit-entry") { tx in
            let old = try Self.entry(id, in: tx)
            let clean = try Self.validated(details, replacing: old, in: tx)
            var new = old
            new.racerName = clean.racerName
            new.carName = clean.carName
            new.levelID = clean.levelID
            new.class = clean.class
            new.bodyType = clean.bodyType
            if let carNumber {
                try Self.requireFree(carNumber, among: try tx.entryRecords(), except: old.id)
                new.carNumber = carNumber
            }
            try Self.save(old, new, in: tx)
            return try Self.makeUpsForGroupChange(from: old, to: new, in: tx)
        }
    }

    /// Weighing marks the car present. A weight over the limit still saves, with the override
    /// logged on the weight row.
    public func weigh(_ id: EntryID, text: String) throws {
        guard let weight = Weight(parsing: text) else { throw EngineError.invalidWeight }
        try execute("weigh-entry") { tx in
            let old = try Self.liveEntry(id, in: tx)
            var new = old
            new.weight = weight
            new.checkedIn = true
            let limit = try tx.settingsRecord().settings.weightLimit
            try Self.save(
                old, new, reasons: weight.isWithin(limit: limit) ? [:] : ["weight": "over limit"],
                in: tx)
        }
    }

    public func inspect(_ id: EntryID, _ result: Inspection) throws {
        try execute("inspect-entry") { tx in
            let old = try Self.liveEntry(id, in: tx)
            var new = old
            new.inspection = result
            new.checkedIn = true
            try Self.save(old, new, in: tx)
        }
    }

    public func setCheckedIn(_ id: EntryID, _ present: Bool) throws {
        try execute("set-checked-in") { tx in
            let old = try Self.liveEntry(id, in: tx)
            var new = old
            new.checkedIn = present
            try Self.save(old, new, in: tx)
        }
    }

    /// Lets a car be scheduled although it is not Ready; the reason is the audit trail.
    public func setOverrideReady(_ id: EntryID, _ enabled: Bool, reason: String) throws {
        let reason = reason.trimmingWhitespace
        guard !reason.isEmpty else { throw EngineError.overrideReasonRequired }
        try execute("set-override-ready") { tx in
            let old = try Self.liveEntry(id, in: tx)
            var new = old
            new.overrideReady = enabled
            try Self.save(old, new, reasons: ["override_ready": reason], in: tx)
        }
    }

    /// Its heat lanes stay, so reinstating fills them again.
    public func withdraw(_ id: EntryID) throws {
        try execute("withdraw-entry") { tx in
            let old = try Self.liveEntry(id, in: tx)
            guard old.withdrawnAt == nil else { return }
            var new = old
            new.withdrawnAt = tx.at
            try Self.save(old, new, in: tx)
        }
    }

    /// Runs and heat lanes are kept; the car leaves the rankings.
    public func remove(_ id: EntryID, reason: String?) throws {
        let reason = reason?.trimmingWhitespace
        try execute("remove-entry") { tx in
            let old = try Self.entry(id, in: tx)
            guard old.removedAt == nil else { return }
            var new = old
            new.removedAt = tx.at
            new.removedReason = reason?.isEmpty == false ? reason : nil
            try Self.save(old, new, in: tx)
        }
    }

    /// Keeps the car's program level and runs. Returns the make-up heats created for the lanes the
    /// car still needs in the Open group.
    @discardableResult
    public func moveToOpen(_ id: EntryID) throws -> [Int] {
        try execute("move-to-open") { tx in
            let old = try Self.liveEntry(id, in: tx)
            guard old.class != .open else { return [] }
            guard try tx.settingsRecord().settings.openClassEnabled else {
                throw EngineError.openClassDisabled
            }
            var new = old
            new.class = .open
            try Self.save(old, new, in: tx)
            return try Self.makeUpsForGroupChange(from: old, to: new, in: tx)
        }
    }

    /// Numbers each active unnumbered car, oldest first, with the lowest number no car uses, from 1.
    @discardableResult
    public func assignNumbers() throws -> [EntryID: Int] {
        try execute("assign-numbers") { tx in
            let all = try tx.entryRecords()
            var used = Set(all.compactMap(\.carNumber))
            var next = 1
            var assigned: [EntryID: Int] = [:]
            for old in all where old.carNumber == nil && old.removedAt == nil {
                while used.contains(next) { next += 1 }
                var new = old
                new.carNumber = next
                used.insert(next)
                try Self.save(old, new, in: tx)
                assigned[EntryID(old.id!)] = next
            }
            return assigned
        }
    }

    nonisolated static func entry(_ id: EntryID, in tx: AuditTransaction) throws
        -> EntryRecord
    {
        guard let record = try tx.entryRecord(id: id.rawValue) else {
            throw EngineError.entryNotFound(id)
        }
        return record
    }

    nonisolated static func liveEntry(_ id: EntryID, in tx: AuditTransaction) throws
        -> EntryRecord
    {
        let record = try entry(id, in: tx)
        if record.removedAt != nil { throw EngineError.entryRemoved(id) }
        return record
    }

    nonisolated static func requireFree(
        _ number: Int, among all: [EntryRecord], except id: Int64?
    ) throws {
        guard number >= 1 else { throw EngineError.invalidCarNumber(number) }
        if all.contains(where: { $0.carNumber == number && $0.id != id }) {
            throw EngineError.duplicateCarNumber(number)
        }
    }

    nonisolated static func validated(
        _ details: EntryDetails, replacing current: EntryRecord?, in tx: AuditTransaction
    ) throws -> EntryDetails {
        var clean = details
        clean.racerName = details.racerName.trimmingWhitespace
        clean.carName = details.carName.trimmingWhitespace
        guard !clean.racerName.isEmpty else { throw EngineError.racerNameRequired }
        if clean.class == .official, clean.levelID == nil { throw EngineError.levelRequired }
        if let levelID = clean.levelID, levelID != current?.levelID {
            guard let level = try tx.levelRecord(id: levelID) else {
                throw EngineError.levelNotFound(levelID)
            }
            guard level.enabled else { throw EngineError.levelDisabled(levelID) }
        }
        if clean.class == .open, current?.class != .open,
            try !tx.settingsRecord().settings.openClassEnabled
        {
            throw EngineError.openClassDisabled
        }
        return clean
    }

    nonisolated static func save(
        _ old: EntryRecord, _ new: EntryRecord, reasons: [String: String] = [:],
        in tx: AuditTransaction
    ) throws {
        let changes = fieldChanges(from: old, to: new)
        guard !changes.isEmpty else { return }
        let plain = changes.filter { reasons[$0.field] == nil }
        if !plain.isEmpty { try tx.update(new, changes: plain, reason: nil) }
        for change in changes {
            if let reason = reasons[change.field] {
                try tx.update(new, changes: [change], reason: reason)
            }
        }
    }

    private nonisolated static func fieldChanges(from old: EntryRecord, to new: EntryRecord)
        -> [FieldChange]
    {
        let fields: [(String, String?, String?)] = [
            ("racer_name", old.racerName, new.racerName),
            ("car_name", old.carName, new.carName),
            ("car_number", old.carNumber.map(String.init), new.carNumber.map(String.init)),
            ("level_id", old.levelID.map { String($0.rawValue) }, new.levelID.map { String($0.rawValue) }),
            ("class", old.class.rawValue, new.class.rawValue),
            ("body_type", old.bodyType.rawValue, new.bodyType.rawValue),
            ("checked_in", old.checkedIn ? "1" : "0", new.checkedIn ? "1" : "0"),
            ("weight", old.weight.map { String($0.hundredths) }, new.weight.map { String($0.hundredths) }),
            ("inspection", old.inspection.rawValue, new.inspection.rawValue),
            ("override_ready", old.overrideReady ? "1" : "0", new.overrideReady ? "1" : "0"),
            (
                "withdrawn_at", old.withdrawnAt.map { String($0.microsecondsSinceEpoch) },
                new.withdrawnAt.map { String($0.microsecondsSinceEpoch) }
            ),
            (
                "removed_at", old.removedAt.map { String($0.microsecondsSinceEpoch) },
                new.removedAt.map { String($0.microsecondsSinceEpoch) }
            ),
            ("removed_reason", old.removedReason, new.removedReason),
        ]
        return fields.filter { $0.1 != $0.2 }.map { FieldChange(field: $0.0, old: $0.1, new: $0.2) }
    }
}

extension String {
    fileprivate var trimmingWhitespace: String {
        var scalars = Substring(self)
        while let first = scalars.first, first.isWhitespace { scalars.removeFirst() }
        while let last = scalars.last, last.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }
}

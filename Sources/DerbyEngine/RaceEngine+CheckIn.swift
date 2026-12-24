import DerbyCore
import DerbyStore

/// The check-in form as saved: every field is the value the car should end up with.
public struct CheckInSave: Sendable, Equatable {
    public var details: EntryDetails
    /// Nil registers a new car unnumbered or keeps an unnumbered car unnumbered; an existing
    /// number cannot be cleared.
    public var carNumber: Int?
    /// Nil clears the weight.
    public var weight: Weight?
    public var inspection: Inspection
    /// Changes the class to Open, keeping the program level.
    public var moveToOpen: Bool

    public init(
        details: EntryDetails, carNumber: Int?, weight: Weight?, inspection: Inspection,
        moveToOpen: Bool = false
    ) {
        self.details = details
        self.carNumber = carNumber
        self.weight = weight
        self.inspection = inspection
        self.moveToOpen = moveToOpen
    }
}

extension RaceEngine {
    /// Adds the car (nil `id`) or edits it, and applies weight, inspection and presence, in one
    /// audited transaction. Saving marks an active car present; a withdrawn car's presence is
    /// left as it was. A changed level or class makes up lanes as `editEntry` does.
    @discardableResult
    public func saveCheckIn(_ id: EntryID?, _ form: CheckInSave) throws -> EntryID {
        try execute("save-check-in") { tx in
            var details = form.details
            if form.moveToOpen { details.class = .open }
            let existing = try id.map { try Self.liveEntry($0, in: tx) }
            let clean = try Self.validated(details, replacing: existing, in: tx)
            let all = try tx.entryRecords()
            if let number = form.carNumber {
                try Self.requireFree(number, among: all, except: existing?.id)
            } else if existing?.carNumber != nil {
                throw EngineError.carNumberCannotBeCleared
            }

            var old: EntryRecord
            if let existing {
                old = existing
            } else {
                var record = EntryRecord(
                    racerName: clean.racerName, carName: clean.carName, carNumber: form.carNumber,
                    levelID: clean.levelID, class: clean.class, bodyType: clean.bodyType)
                record.id = try tx.insert(&record)
                old = record
            }

            var new = old
            new.racerName = clean.racerName
            new.carName = clean.carName
            new.carNumber = form.carNumber ?? old.carNumber
            new.levelID = clean.levelID
            new.class = clean.class
            new.bodyType = clean.bodyType
            new.weight = form.weight
            new.inspection = form.inspection
            if old.withdrawnAt == nil { new.checkedIn = true }

            let limit = try tx.settingsRecord().settings.weightLimit
            let overLimit = form.weight.map { !$0.isWithin(limit: limit) } ?? false
            try Self.save(
                old, new, reasons: overLimit ? ["weight": "over limit"] : [:], in: tx)
            if existing != nil { _ = try Self.makeUpsForGroupChange(from: old, to: new, in: tx) }
            return EntryID(old.id!)
        }
    }
}

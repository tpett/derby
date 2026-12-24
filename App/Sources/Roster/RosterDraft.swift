import DerbyCore
import Foundation

enum CarNumberInput: Equatable {
    case unnumbered
    case number(Int)
    case invalid
}

/// The form's fields in check-in order: number, name, photo, weight, inspection.
struct RosterDraft: Equatable {
    enum Problem: CaseIterable, Equatable {
        case invalidNumber, nameRequired, levelRequired, invalidWeight

        var reason: String {
            switch self {
            case .invalidNumber: "Enter a whole car number of 1 or more, or leave it blank."
            case .nameRequired: "Enter the racer's name."
            case .levelRequired: "Choose a program level."
            case .invalidWeight: "Enter a weight such as 4.96."
            }
        }
    }

    var entryID: EntryID?
    var carNumber = ""
    var racerName = ""
    var carName = ""
    var levelID: LevelID?
    var racerClass: RacerClass = .official
    var bodyType: BodyType = .wood
    var weight = ""
    var inspection: Inspection = .none
    /// A photo chosen before the car exists; it is stored when the racer is saved.
    var pendingPhoto: URL?

    init(defaultLevel: LevelID?) {
        levelID = defaultLevel
    }

    init(entry: Entry) {
        entryID = entry.id
        carNumber = entry.carNumber.map(String.init) ?? ""
        racerName = entry.racerName
        carName = entry.carName
        levelID = entry.levelID
        racerClass = entry.class
        bodyType = entry.bodyType
        weight = entry.weight?.text ?? ""
        inspection = entry.inspection
    }

    var number: CarNumberInput {
        let text = carNumber.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .unnumbered }
        guard text.utf8.allSatisfy({ (0x30...0x39).contains($0) }), let value = Int(text),
            value >= 1
        else { return .invalid }
        return .number(value)
    }

    var weightValue: Weight? { Weight(parsing: weight) }

    var problem: Problem? {
        if number == .invalid { return .invalidNumber }
        if racerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .nameRequired
        }
        if racerClass == .official, levelID == nil { return .levelRequired }
        if !weight.trimmingCharacters(in: .whitespaces).isEmpty, weightValue == nil {
            return .invalidWeight
        }
        return nil
    }

    /// The status the car will have once saved. Saving marks it present.
    func chip(weightLimit: Weight) -> StatusChip {
        Entry(
            id: entryID ?? EntryID(0), racerName: racerName, carName: carName, carNumber: nil,
            levelID: levelID, class: racerClass, bodyType: bodyType, checkedIn: true,
            weight: weightValue, inspection: inspection
        ).statusChip(weightLimit: weightLimit)
    }
}

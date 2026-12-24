import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRosterAddEditTests {
    @Test func addingACarStoresItUncheckedWithOneAuditRow() async throws {
        try await withEngine(now: at(700)) { h in
            let id = try h.engine.addEntry(details(), carNumber: 12)
            let entry = try h.entry(id.rawValue)
            #expect(entry.racerName == "Pat Example")
            #expect(entry.carName == "Rocket")
            #expect(entry.carNumber == 12)
            #expect(entry.levelID == LevelID(1))
            #expect(entry.class == .official)
            #expect(entry.checkedIn == false)
            #expect(entry.weight == nil)
            #expect(entry.inspection == .none)
            let rows = try h.rows("add-entry")
            #expect(rows.count == 1)
            #expect(rows[0].entity == "entry")
            #expect(rows[0].entityID == id.rawValue)
            #expect(rows[0].at == at(700))
        }
    }

    @Test func addingTrimsNames() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(racer: "  Pat Example\n", car: " Rocket "), carNumber: 1)
            let entry = try h.entry(id.rawValue)
            #expect(entry.racerName == "Pat Example")
            #expect(entry.carName == "Rocket")
        }
    }

    @Test(arguments: ["", "   ", "\n\t"]) func aBlankRacerNameIsRefused(name: String) async throws {
        try await withEngine { h in
            #expect(throws: EngineError.racerNameRequired) {
                try h.engine.addEntry(details(racer: name), carNumber: 1)
            }
            let count = try h.entryCount()
            #expect(count == 0)
        }
    }

    @Test(arguments: [0, -1, -50]) func aNumberBelowOneIsRefused(number: Int) async throws {
        try await withEngine { h in
            #expect(throws: EngineError.invalidCarNumber(number)) {
                try h.engine.addEntry(details(), carNumber: number)
            }
            let count = try h.entryCount()
            #expect(count == 0)
        }
    }

    @Test(arguments: RacerClass.allCases) func aDuplicateNumberIsRefusedAcrossClasses(
        existing: RacerClass
    ) async throws {
        try await withEngine { h in
            try h.addEntry(number: 7, class: existing)
            for racerClass in RacerClass.allCases {
                #expect(throws: EngineError.duplicateCarNumber(7)) {
                    try h.engine.addEntry(
                        details(level: racerClass == .open ? nil : 1, class: racerClass),
                        carNumber: 7)
                }
            }
            let count = try h.entryCount()
            #expect(count == 1)
        }
    }

    @Test func aWithdrawnOrRemovedCarStillOwnsItsNumber() async throws {
        try await withEngine { h in
            try h.addEntry(number: 3, withdrawn: true)
            try h.addEntry(number: 4, removed: true)
            for number in [3, 4] {
                #expect(throws: EngineError.duplicateCarNumber(number)) {
                    try h.engine.addEntry(details(), carNumber: number)
                }
            }
        }
    }

    @Test func anOfficialCarNeedsALevel() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.levelRequired) {
                try h.engine.addEntry(details(level: nil), carNumber: 1)
            }
            let count = try h.entryCount()
            #expect(count == 0)
        }
    }

    @Test func anOpenCarMayHaveNoLevel() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(level: nil, class: .open), carNumber: 1)
            let entry = try h.entry(id.rawValue)
            #expect(entry.class == .open)
            #expect(entry.levelID == nil)
        }
    }

    @Test func anUnknownLevelIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.levelNotFound(LevelID(99))) {
                try h.engine.addEntry(details(level: 99), carNumber: 1)
            }
        }
    }

    @Test func aDisabledLevelIsRefused() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            #expect(throws: EngineError.levelDisabled(LevelID(2))) {
                try h.engine.addEntry(details(level: 2), carNumber: 1)
            }
        }
    }

    @Test func openCarsAreRefusedWhileTheOpenClassIsOff() async throws {
        try await withEngine { h in
            try h.setUpOpenClass(enabled: false)
            #expect(throws: EngineError.openClassDisabled) {
                try h.engine.addEntry(details(level: nil, class: .open), carNumber: 1)
            }
        }
    }

    @Test func editingChangesEveryFieldWithOneAuditRowEachSharingAGroup() async throws {
        try await withEngine(now: at(800)) { h in
            let id = try h.addEntry(number: 5)
            let before = try h.auditRows().count
            try h.engine.editEntry(
                EntryID(id),
                details(racer: "Sam Sample", car: "Bolt", level: 2, body: .printed), carNumber: 6)
            let entry = try h.entry(id)
            #expect(entry.racerName == "Sam Sample")
            #expect(entry.carName == "Bolt")
            #expect(entry.carNumber == 6)
            #expect(entry.levelID == LevelID(2))
            #expect(entry.bodyType == .printed)
            let rows = try h.rows("edit-entry")
            #expect(try h.auditRows().count == before + 5)
            #expect(
                Set(rows.compactMap(\.field))
                    == ["racer_name", "car_name", "car_number", "level_id", "body_type"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            let byField = Dictionary(uniqueKeysWithValues: rows.map { ($0.field!, $0) })
            #expect(byField["car_number"]?.old == "5")
            #expect(byField["car_number"]?.new == "6")
            #expect(byField["level_id"]?.old == "1")
            #expect(byField["level_id"]?.new == "2")
            #expect(byField["body_type"]?.new == "printed")
            #expect(rows.allSatisfy { $0.entityID == id && $0.at == at(800) })
        }
    }

    @Test func editingWithoutAnyChangeWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            let before = try h.auditRows().count
            try h.engine.editEntry(
                EntryID(id), details(racer: "Racer 5", car: "Car 5"), carNumber: 5)
            try h.engine.editEntry(EntryID(id), details(racer: "Racer 5", car: "Car 5"))
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func omittingTheNumberKeepsIt() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            try h.engine.editEntry(EntryID(id), details(racer: "Renamed"))
            #expect(try h.entry(id).carNumber == 5)
            #expect(try h.entry(id).racerName == "Renamed")
        }
    }

    @Test func editingToAnotherCarsNumberIsRefusedAndWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            try h.addEntry(number: 6, class: .open)
            let before = try h.auditRows().count
            #expect(throws: EngineError.duplicateCarNumber(6)) {
                try h.engine.editEntry(
                    EntryID(id), details(racer: "Renamed", car: "Other"), carNumber: 6)
            }
            #expect(try h.entry(id).racerName == "Racer 5")
            #expect(try h.entry(id).carNumber == 5)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func editingToAnInvalidNumberIsRefused() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            #expect(throws: EngineError.invalidCarNumber(0)) {
                try h.engine.editEntry(EntryID(id), details(racer: "Racer 5", car: "Car 5"), carNumber: 0)
            }
        }
    }

    @Test func editingAnUnknownCarIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.entryNotFound(EntryID(42))) {
                try h.engine.editEntry(EntryID(42), details())
            }
        }
    }

    @Test func aRemovedCarCanBeCorrected() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5, removed: true)
            try h.engine.editEntry(
                EntryID(id), details(racer: "Fixed", car: "Bolt", level: 2, body: .printed),
                carNumber: 8)
            let entry = try h.entry(id)
            #expect(entry.racerName == "Fixed")
            #expect(entry.carName == "Bolt")
            #expect(entry.carNumber == 8)
            #expect(entry.levelID == LevelID(2))
            #expect(entry.bodyType == .printed)
            #expect(entry.removedAt == at(2))
        }
    }

    @Test func editingARemovedCarStillRefusesADuplicateNumber() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5, removed: true)
            try h.addEntry(number: 6)
            #expect(throws: EngineError.duplicateCarNumber(6)) {
                try h.engine.editEntry(EntryID(id), details(), carNumber: 6)
            }
        }
    }

    @Test(arguments: ["", " ", "\u{00A0}", "\u{3000}\u{2003}"])
    func aBlankRacerNameIsRefusedWhenEditing(name: String) async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            let before = try h.auditRows().count
            #expect(throws: EngineError.racerNameRequired) {
                try h.engine.editEntry(EntryID(id), details(racer: name))
            }
            #expect(try h.entry(id).racerName == "Racer 5")
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func unicodeNamesKeepTheirScalarsAndLoseOnlyOuterWhitespace() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(
                details(racer: "\u{00A0}Zoe\u{0308} \u{1F3CE}\u{FE0F}\u{3000}", car: "\u{2003}\u{6F3F}\u{5B57} Car "),
                carNumber: 1)
            let entry = try h.entry(id.rawValue)
            #expect(entry.racerName == "Zoe\u{0308} \u{1F3CE}\u{FE0F}")
            #expect(entry.carName == "\u{6F3F}\u{5B57} Car")
        }
    }

    @Test func aWithdrawnCarCanBeEdited() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5, withdrawn: true)
            try h.engine.editEntry(EntryID(id), details(racer: "Renamed"))
            #expect(try h.entry(id).racerName == "Renamed")
        }
    }

    @Test func switchingAnOfficialCarToOpenRequiresTheOpenClassOn() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5)
            try h.setUpOpenClass(enabled: false)
            #expect(throws: EngineError.openClassDisabled) {
                try h.engine.editEntry(
                    EntryID(id), details(racer: "Racer 5", car: "Car 5", class: .open))
            }
        }
    }

    @Test func switchingAnOpenCarToOfficialRequiresALevel() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5, class: .open)
            #expect(throws: EngineError.levelRequired) {
                try h.engine.editEntry(
                    EntryID(id), details(racer: "Racer 5", car: "Car 5", level: nil))
            }
            try h.engine.editEntry(EntryID(id), details(racer: "Racer 5", car: "Car 5", level: 3))
            #expect(try h.entry(id).class == .official)
            #expect(try h.entry(id).levelID == LevelID(3))
        }
    }

    @Test func aCarAlreadyInADisabledLevelCanStillBeRenamed() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 5, level: 2)
            try h.store.perform("seed", at: at(1)) { tx in
                var level = try tx.levelRecord(id: LevelID(2))!
                level.enabled = false
                try tx.update(
                    level, changes: [FieldChange(field: "enabled", old: "1", new: "0")], reason: nil)
            }
            try h.engine.editEntry(EntryID(id), details(racer: "Renamed", level: 2))
            #expect(try h.entry(id).racerName == "Renamed")
        }
    }

    @Test func aRefusedAddLeavesTheSnapshotAndAuditUntouched() async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            #expect(throws: EngineError.racerNameRequired) {
                try h.engine.addEntry(details(racer: ""), carNumber: 1)
            }
            #expect(try h.auditRows().count == before)
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineSaveCheckInTests {
    private func form(
        _ d: EntryDetails = details(), number: Int? = nil, weight: Int? = nil,
        inspection: Inspection = .none, moveToOpen: Bool = false
    ) -> CheckInSave {
        CheckInSave(
            details: d, carNumber: number, weight: weight.map { Weight(hundredths: $0) },
            inspection: inspection, moveToOpen: moveToOpen)
    }

    @Test func aNewCarIsAddedWeighedInspectedAndCheckedInInOneAuditGroup() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, weight: 490, inspection: .passed))
            let car = try h.entry(id.rawValue)
            #expect(car.carNumber == 7)
            #expect(car.weight == Weight(hundredths: 490))
            #expect(car.inspection == .passed)
            #expect(car.checkedIn)
            let rows = try h.rows("save-check-in")
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(try h.auditRows().count == rows.count)
            #expect(Set(rows.compactMap(\.field)).isSuperset(of: ["weight", "inspection", "checked_in"]))
        }
    }

    @Test func publishesTheSnapshotOnce() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, weight: 490))
            #expect(h.engine.snapshot.roster.map(\.id) == [id])
            #expect(h.engine.snapshot.roster[0].checkedIn)
        }
    }

    @Test func editingChangesDetailsAndKeepsAnUnchangedWeight() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, weight: 490))
            let before = try h.auditRows().count
            try h.engine.saveCheckIn(id, form(details(racer: "New Name"), number: 7, weight: 490))
            let rows = Array(try h.auditRows().dropFirst(before))
            #expect(rows.map(\.field) == ["racer_name"])
        }
    }

    @Test func savingAnOverLimitWeightLogsTheOverrideOnTheWeightRow() async throws {
        try await withEngine { h in
            try h.engine.saveCheckIn(nil, form(number: 7, weight: 504))
            let weight = try h.rows("save-check-in").first { $0.field == "weight" }
            #expect(weight?.reason == "over limit")
        }
    }

    @Test func clearingTheWeightPersistsTheClear() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, weight: 490))
            try h.engine.saveCheckIn(id, form(number: 7, weight: nil))
            #expect(try h.entry(id.rawValue).weight == nil)
        }
    }

    @Test func clearingAnExistingCarNumberIsRefusedAndWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7))
            let before = try h.auditRows().count
            #expect(throws: EngineError.carNumberCannotBeCleared) {
                try h.engine.saveCheckIn(id, form(details(racer: "Changed"), number: nil))
            }
            #expect(try h.auditRows().count == before)
            #expect(try h.entry(id.rawValue).racerName == "Pat Example")
        }
    }

    @Test func anUnnumberedCarCanStayUnnumbered() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: nil))
            try h.engine.saveCheckIn(id, form(details(racer: "Renamed"), number: nil))
            #expect(try h.entry(id.rawValue).carNumber == nil)
        }
    }

    @Test func aFailingStepRollsBackTheWholeSave() async throws {
        try await withEngine { h in
            let taken = try h.engine.saveCheckIn(nil, form(number: 7))
            _ = taken
            let before = try h.auditRows().count
            let count = try h.entryCount()
            #expect(throws: EngineError.duplicateCarNumber(7)) {
                try h.engine.saveCheckIn(nil, form(number: 7, weight: 490, inspection: .passed))
            }
            #expect(try h.entryCount() == count)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func aRefusedEditLeavesEarlierFieldsUntouched() async throws {
        try await withEngine { h in
            let a = try h.engine.saveCheckIn(nil, form(number: 7))
            _ = try h.engine.saveCheckIn(nil, form(number: 8))
            let before = try h.auditRows().count
            #expect(throws: EngineError.duplicateCarNumber(8)) {
                try h.engine.saveCheckIn(
                    a, form(details(racer: "Changed"), number: 8, weight: 490, inspection: .passed))
            }
            let car = try h.entry(a.rawValue)
            #expect(car.racerName == "Pat Example")
            #expect(car.weight == nil)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func aChangedWeightDoesNotCheckInAWithdrawnAbsentCar() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 7)
            try h.engine.withdraw(id)
            try h.engine.saveCheckIn(id, form(number: 7, weight: 490))
            let car = try h.entry(id.rawValue)
            #expect(car.weight == Weight(hundredths: 490))
            #expect(car.checkedIn == false)
            #expect(car.withdrawnAt != nil)
        }
    }

    @Test func aChangedInspectionDoesNotCheckInAWithdrawnAbsentCar() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 7)
            try h.engine.withdraw(id)
            try h.engine.saveCheckIn(id, form(number: 7, inspection: .failed))
            let car = try h.entry(id.rawValue)
            #expect(car.inspection == .failed)
            #expect(car.checkedIn == false)
        }
    }

    @Test func aWithdrawnCarThatWasPresentStaysPresent() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 7)
            try h.engine.setCheckedIn(id, true)
            try h.engine.withdraw(id)
            try h.engine.saveCheckIn(id, form(number: 7, weight: 490))
            #expect(try h.entry(id.rawValue).checkedIn)
        }
    }

    @Test func savingAnActiveAbsentCarMarksItPresent() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 7)
            try h.engine.saveCheckIn(id, form(number: 7))
            #expect(try h.entry(id.rawValue).checkedIn)
        }
    }

    private func racedCar(_ h: EngineHarness) throws -> (id: EntryID, number: Int) {
        try h.engine.updateSettings { $0.grouping = .separate }
        try h.addReadyCars(5)
        try h.engine.buildSchedule(seed: 1)
        let heats = try h.storedHeats()
        let id = try #require(heats[0].lanes.compactMap { $0 }.first.map(EntryID.init))
        try h.acceptPresent(heats[0].id)
        for heat in heats.dropFirst() where heat.lanes.contains(id.rawValue) {
            try h.engine.skipHeat(Int(heat.id))
        }
        return (id, try #require(try h.entryRecord(id.rawValue).carNumber))
    }

    @Test func savingANewLevelAfterRacingMakesUpTheLanesStillNeeded() async throws {
        try await withEngine { h in
            let car = try racedCar(h)
            let counted = try h.allRuns().filter { $0.entryID == car.id.rawValue }.map(\.lane)
            let before = try h.storedHeats().count
            let start = try h.auditRows().count
            try h.engine.saveCheckIn(
                car.id, form(details(level: 2), number: car.number, weight: 490, inspection: .passed))
            let made = Array(try h.storedHeats().dropFirst(before))
            #expect(made.count == 4 - counted.count)
            #expect(made.allSatisfy { $0.group == "level-2" && $0.kind == .oneOff && $0.counts })
            let lanes = made.compactMap { $0.lanes.firstIndex(of: car.id.rawValue).map { $0 + 1 } }
            #expect(Set(lanes).isDisjoint(with: counted))
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["save-check-in"])
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func movingToOpenAtCheckInAfterRacingMakesUpTheLanesInTheOpenGroup() async throws {
        try await withEngine { h in
            let car = try racedCar(h)
            let before = try h.storedHeats().count
            try h.engine.saveCheckIn(
                car.id,
                form(details(level: 1), number: car.number, weight: 490, inspection: .failed, moveToOpen: true))
            let made = Array(try h.storedHeats().dropFirst(before))
            #expect(!made.isEmpty)
            #expect(made.allSatisfy { $0.group == "open" && $0.counts })
        }
    }

    @Test func savingTheSameLevelAfterRacingMakesNothing() async throws {
        try await withEngine { h in
            let car = try racedCar(h)
            let heats = try h.storedHeats()
            try h.engine.saveCheckIn(
                car.id, form(details(level: 1), number: car.number, weight: 480, inspection: .passed))
            #expect(try h.storedHeats() == heats)
        }
    }

    @Test func moveToOpenChangesTheClassKeepingTheLevelInTheSameGroup() async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, inspection: .failed, moveToOpen: true))
            let car = try h.entry(id.rawValue)
            #expect(car.class == .open)
            #expect(car.levelID == LevelID(1))
            #expect(Set(try h.rows("save-check-in").map(\.groupID)).count == 1)
        }
    }

    @Test func moveToOpenIsRefusedWhenTheOpenClassIsOffAndSavesNothing() async throws {
        try await withEngine { h in
            try h.setUpOpenClass(enabled: false)
            let count = try h.entryCount()
            #expect(throws: EngineError.openClassDisabled) {
                try h.engine.saveCheckIn(nil, form(number: 7, inspection: .failed, moveToOpen: true))
            }
            #expect(try h.entryCount() == count)
        }
    }

    @Test func aRemovedCarCannotBeSaved() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 7)
            try h.engine.remove(id, reason: nil)
            #expect(throws: EngineError.entryRemoved(id)) {
                try h.engine.saveCheckIn(id, form(number: 7))
            }
        }
    }

    @Test func anUnknownCarIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.entryNotFound(EntryID(99))) {
                try h.engine.saveCheckIn(EntryID(99), form(number: 7))
            }
        }
    }

    @Test(arguments: [Inspection.none, .passed, .failed]) func everyInspectionValueSaves(
        _ inspection: Inspection
    ) async throws {
        try await withEngine { h in
            let id = try h.engine.saveCheckIn(nil, form(number: 7, inspection: inspection))
            #expect(try h.entry(id.rawValue).inspection == inspection)
        }
    }
}

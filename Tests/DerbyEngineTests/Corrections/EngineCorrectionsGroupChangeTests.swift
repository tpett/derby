import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsGroupChange")
struct EngineCorrectionsGroupChangeTests {
    private func raced(_ h: EngineHarness, separate: Bool = true) throws -> (car: EntryID, skipped: Int) {
        if separate { try h.engine.updateSettings { $0.grouping = .separate } }
        let cars = try h.addReadyCars(5)
        try h.engine.buildSchedule(seed: 1)
        let heats = try h.storedHeats()
        let car = cars[0]
        try h.acceptPresent(heats[0].id)
        var skipped = 0
        for heat in heats.dropFirst() where heat.lanes.contains(car.rawValue) {
            try h.engine.skipHeat(Int(heat.id))
            skipped += 1
        }
        return (car, skipped)
    }

    @Test func changingLevelMakesUpTheLanesStillNeededInTheNewGroup() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            let counted = try h.allRuns().filter { $0.entryID == car.rawValue }.map(\.lane)
            let runs = try h.allRuns()
            let before = try h.storedHeats().count
            let created = try h.engine.editEntry(car, details(level: 2))
            #expect(created.count == 4 - counted.count)
            let made = try h.storedHeats().suffix(created.count)
            #expect(made.allSatisfy { $0.group == "level-2" && $0.kind == .oneOff && $0.counts })
            let lanes = made.compactMap { $0.lanes.firstIndex(of: car.rawValue).map { $0 + 1 } }
            #expect(Set(lanes).isDisjoint(with: counted))
            #expect(try h.storedHeats().count == before + created.count)
            #expect(try h.allRuns() == runs)
        }
    }

    @Test func theNewGroupFollowsTheGroupingSetting() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h, separate: false)
            let created = try h.engine.editEntry(car, details(level: 2))
            let made = try h.storedHeats().suffix(created.count)
            #expect(!created.isEmpty)
            #expect(made.allSatisfy { $0.group == "official" })
        }
    }

    @Test func theCarsStandingsMoveWithItsRunsKept() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            try h.engine.editEntry(car, details(level: 2))
            let entry = try #require(h.engine.snapshot.roster.first { $0.id == car })
            #expect(entry.levelID == LevelID(2))
            #expect(try h.allRuns().contains { $0.entryID == car.rawValue })
        }
    }

    @Test func theChangeAndItsMakeUpsAreOneAuditedTransaction() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            let start = try h.auditRows().count
            try h.engine.editEntry(car, details(level: 2))
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["edit-entry"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.contains { $0.entity == "entry" && $0.field == "level_id" })
            #expect(rows.contains { $0.entity == "heat" })
        }
    }

    @Test func aCarThatStillHasQueuedHeatsNeedsNoMakeUps() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.grouping = .separate }
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            #expect(try h.engine.editEntry(cars[0], details(level: 2)).isEmpty)
            #expect(try h.storedHeats() == heats)
        }
    }

    @Test func editingOnlyTheNameMakesNothing() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            let before = try h.storedHeats()
            #expect(try h.engine.editEntry(car, details(racer: "New Name")).isEmpty)
            #expect(try h.storedHeats() == before)
        }
    }

    @Test func withNoScheduleBuiltThereIsNothingToMakeUp() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: 1)
            #expect(try h.engine.editEntry(car, details(level: 2)).isEmpty)
            #expect(try h.rowCount("heat") == 0)
        }
    }

    @Test func aCarThatCannotBeScheduledGetsNoMakeUpsButStillChanges() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            try h.engine.setCheckedIn(car, false)
            #expect(try h.engine.editEntry(car, details(level: 2)).isEmpty)
            #expect(try h.entryRecord(car.rawValue).levelID == 2)
        }
    }

    @Test func aRefusedChangeMakesNoHeats() async throws {
        try await withEngine { h in
            let (car, _) = try raced(h)
            let before = try h.storedHeats()
            #expect(throws: EngineError.levelNotFound(LevelID(99))) {
                try h.engine.editEntry(car, details(level: 99))
            }
            #expect(try h.storedHeats() == before)
        }
    }

    @Test func movingToOpenMakesUpTheLanesInTheOpenGroup() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.openClassEnabled = true }
            let (car, _) = try raced(h)
            let created = try h.engine.moveToOpen(car)
            #expect(!created.isEmpty)
            let made = try h.storedHeats().suffix(created.count)
            #expect(made.allSatisfy { $0.group == "open" && $0.counts })
        }
    }

    @Test func movingAnOpenCarAgainChangesNothing() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.openClassEnabled = true }
            let car = try h.addReadyCar(number: 1, class: .open)
            #expect(try h.engine.moveToOpen(car).isEmpty)
        }
    }
}

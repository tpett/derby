import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRosterNumbersTests {
    @Test func aCarAddedWithoutANumberIsUnnumbered() async throws {
        try await withEngine { h in
            let first = try h.engine.addEntry(details(), carNumber: nil)
            let second = try h.engine.addEntry(details(racer: "Sam"), carNumber: nil)
            #expect(try h.entry(first.rawValue).carNumber == nil)
            #expect(try h.entry(second.rawValue).carNumber == nil)
        }
    }

    @Test func assigningFillsUnusedNumbersFromOneInEntryOrder() async throws {
        try await withEngine { h in
            try h.addEntry(number: 2)
            try h.addEntry(number: 4, class: .open)
            try h.addEntry(number: 5, withdrawn: true)
            try h.addEntry(number: 6, removed: true)
            let a = try h.engine.addEntry(details(racer: "A"), carNumber: nil)
            let b = try h.engine.addEntry(details(racer: "B"), carNumber: nil)
            let c = try h.engine.addEntry(details(racer: "C"), carNumber: nil)

            let assigned = try h.engine.assignNumbers()

            #expect(assigned == [a: 1, b: 3, c: 7])
            #expect(try h.entry(a.rawValue).carNumber == 1)
            #expect(try h.entry(b.rawValue).carNumber == 3)
            #expect(try h.entry(c.rawValue).carNumber == 7)
        }
    }

    @Test func assigningLogsOneRowPerCarInOneGroup() async throws {
        try await withEngine(now: at(300)) { h in
            let a = try h.engine.addEntry(details(racer: "A"), carNumber: nil)
            let b = try h.engine.addEntry(details(racer: "B"), carNumber: nil)
            try h.engine.assignNumbers()
            let rows = try h.rows("assign-numbers")
            #expect(rows.count == 2)
            #expect(rows.allSatisfy { $0.field == "car_number" && $0.at == at(300) })
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(Set(rows.compactMap(\.entityID)) == [a.rawValue, b.rawValue])
            let rowA = rows.first { $0.entityID == a.rawValue }
            #expect(rowA?.old == nil)
            #expect(rowA?.new == "1")
        }
    }

    @Test func assigningLeavesNumberedCarsAlone() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 9)
            try h.engine.addEntry(details(), carNumber: nil)
            try h.engine.assignNumbers()
            #expect(try h.entry(id).carNumber == 9)
        }
    }

    @Test func assigningWithNothingToDoWritesNothing() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1)
            let before = try h.auditRows().count
            let assigned = try h.engine.assignNumbers()
            #expect(assigned.isEmpty)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func assigningOnAnEmptyRosterIsEmpty() async throws {
        try await withEngine { h in
            let assigned = try h.engine.assignNumbers()
            #expect(assigned.isEmpty)
        }
    }

    @Test func assigningSkipsRemovedUnnumberedCars() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: nil)
            try h.engine.remove(id, reason: nil)
            let assigned = try h.engine.assignNumbers()
            #expect(assigned.isEmpty)
            #expect(try h.entry(id.rawValue).carNumber == nil)
        }
    }

    @Test func assignedNumbersAreRealNumbersThatBlockDuplicates() async throws {
        try await withEngine { h in
            try h.engine.addEntry(details(), carNumber: nil)
            try h.engine.assignNumbers()
            #expect(throws: EngineError.duplicateCarNumber(1)) {
                try h.engine.addEntry(details(racer: "Other"), carNumber: 1)
            }
        }
    }

    @Test func aNumberedCarCannotBeEditedBackToUnnumbered() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 3)
            #expect(throws: EngineError.invalidCarNumber(0)) {
                try h.engine.editEntry(EntryID(id), details(racer: "Racer 3", car: "Car 3"), carNumber: 0)
            }
        }
    }

    @Test func aFailureOnALaterAssignmentRollsBackEarlierOnes() async throws {
        try await withEngine { h in
            let a = try h.engine.addEntry(details(racer: "A"), carNumber: nil)
            let b = try h.engine.addEntry(details(racer: "B"), carNumber: nil)
            try h.store.database.write {
                try $0.execute(
                    sql: """
                        CREATE TRIGGER refuse_two BEFORE UPDATE OF car_number ON entry
                        WHEN NEW.car_number = 2 BEGIN SELECT RAISE(ABORT, 'refused'); END
                        """)
            }
            let before = try h.auditRows().count
            #expect(throws: (any Error).self) { try h.engine.assignNumbers() }
            #expect(try h.entry(a.rawValue).carNumber == nil)
            #expect(try h.entry(b.rawValue).carNumber == nil)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func assigningFillsOnlyMissingNumbers() async throws {
        try await withEngine { h in
            let numbered = try h.addEntry(number: 40)
            let missing = try h.engine.addEntry(details(), carNumber: nil)
            let assigned = try h.engine.assignNumbers()
            #expect(assigned == [missing: 1])
            #expect(try h.entry(numbered).carNumber == 40)
        }
    }
}

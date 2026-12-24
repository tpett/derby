import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRosterSnapshotTests {
    @Test func aFreshEventHasAnEmptyRoster() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.roster.isEmpty)
        }
    }

    @Test func addingPublishesTheCarAsAnEntryValue() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 12)
            let entry = try #require(h.engine.snapshot.roster.first)
            #expect(h.engine.snapshot.roster.count == 1)
            #expect(entry.id == id)
            #expect(entry.racerName == "Pat Example")
            #expect(entry.carNumber == 12)
            #expect(entry.levelID == LevelID(1))
            #expect(entry.checkedIn == false)
        }
    }

    @Test func anUnnumberedCarPublishesANilNumber() async throws {
        try await withEngine { h in
            try h.engine.addEntry(details(), carNumber: nil)
            #expect(h.engine.snapshot.roster.map(\.carNumber) == [nil])
            try h.engine.assignNumbers()
            #expect(h.engine.snapshot.roster.map(\.carNumber) == [1])
        }
    }

    @Test func theRosterIsOrderedByEntryIDAndIncludesWithdrawnAndRemovedCars() async throws {
        try await withEngine { h in
            let a = try h.addEntry(number: 9)
            let b = try h.addEntry(number: 3, withdrawn: true)
            let c = try h.addEntry(number: 5, removed: true)
            try h.engine.reload()
            let roster = h.engine.snapshot.roster
            #expect(roster.map(\.id) == [a, b, c].map(EntryID.init))
            #expect(roster.map(\.isWithdrawn) == [false, true, false])
            #expect(roster.map(\.isRemoved) == [false, false, true])
        }
    }

    @Test func everySuccessfulCommandUpdatesTheRoster() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 1)
            @MainActor func entry() -> Entry { h.engine.snapshot.roster.first { $0.id == id }! }

            try h.engine.editEntry(id, details(racer: "Renamed"), carNumber: 2)
            #expect(entry().racerName == "Renamed")
            #expect(entry().carNumber == 2)
            try h.engine.weigh(id, text: "4.25")
            #expect(entry().weight == Weight(hundredths: 425))
            #expect(entry().checkedIn)
            try h.engine.setCheckedIn(id, false)
            #expect(entry().checkedIn == false)
            try h.engine.inspect(id, .failed)
            #expect(entry().inspection == .failed)
            try h.engine.setOverrideReady(id, true, reason: "ruled")
            #expect(entry().overrideReady)
            try h.engine.moveToOpen(id)
            #expect(entry().class == .open)
            try h.engine.withdraw(id)
            #expect(entry().isWithdrawn)
            try h.engine.reinstate(id)
            #expect(entry().isWithdrawn == false)
            try h.engine.remove(id, reason: "rule")
            #expect(entry().isRemoved)
            #expect(entry().removedReason == "rule")
        }
    }

    @Test func refusedCommandsAndNoOpsLeaveTheSnapshotUntouched() async throws {
        try await withEngine { h in
            let id = try h.engine.addEntry(details(), carNumber: 1)
            try h.engine.weigh(id, text: "4")
            try h.engine.withdraw(id)
            let before = h.engine.snapshot
            #expect(throws: EngineError.duplicateCarNumber(1)) {
                try h.engine.addEntry(details(racer: "Other"), carNumber: 1)
            }
            #expect(throws: EngineError.invalidWeight) { try h.engine.weigh(id, text: "x") }
            #expect(throws: EngineError.entryNotFound(EntryID(99))) {
                try h.engine.withdraw(EntryID(99))
            }
            try h.engine.withdraw(id)
            try h.engine.weigh(id, text: "4.00")
            try h.engine.assignNumbers()
            #expect(h.engine.snapshot == before)
        }
    }

    @Test func aReopenedEngineSeesTheSameRoster() async throws {
        try await withEngine { h in
            try h.engine.addEntry(details(), carNumber: 4)
            try h.engine.addEntry(details(racer: "Sam"), carNumber: nil)
            let reopened = try RaceEngine(store: h.store)
            #expect(reopened.snapshot.roster == h.engine.snapshot.roster)
            #expect(reopened.snapshot.roster.count == 2)
        }
    }
}

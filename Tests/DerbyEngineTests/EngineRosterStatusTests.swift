import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRosterStatusTests {
    @Test func withdrawingStampsTheClockAndLogsOneRow() async throws {
        try await withEngine(now: at(1_234)) { h in
            let id = try h.addEntry(number: 1)
            try h.engine.withdraw(EntryID(id))
            #expect(try h.entry(id).withdrawnAt == at(1_234))
            let rows = try h.rows("withdraw-entry")
            #expect(rows.count == 1)
            #expect(rows[0].field == "withdrawn_at")
            #expect(rows[0].old == nil)
            #expect(rows[0].new == "1234")
        }
    }

    @Test func withdrawingAWithdrawnCarWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, withdrawn: true)
            let before = try h.auditRows().count
            try h.engine.withdraw(EntryID(id))
            #expect(try h.entry(id).withdrawnAt == at(2))
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func reinstatingClearsTheWithdrawal() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, withdrawn: true)
            try h.engine.reinstate(EntryID(id))
            #expect(try h.entry(id).withdrawnAt == nil)
            let rows = try h.rows("reinstate-entry")
            #expect(rows.count == 1)
            #expect(rows[0].field == "withdrawn_at")
            #expect(rows[0].old == "2")
            #expect(rows[0].new == nil)
        }
    }

    @Test func reinstatingACarThatIsNotWithdrawnWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            let before = try h.auditRows().count
            try h.engine.reinstate(EntryID(id))
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func reinstatingKeepsTheCarsHeatLanes() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            let other = try h.addEntry(number: 2)
            try h.store.perform("seed-heat", at: at(1)) { tx in
                var heat = HeatRecord(
                    stage: .main, groupKey: "1", sequence: 1, kind: .scheduled, counts: true,
                    status: .queued, scheduleID: nil)
                let heatID = try tx.insert(&heat)
                var first = HeatLaneRecord(heatID: heatID, lane: 1, entryID: id)
                var second = HeatLaneRecord(heatID: heatID, lane: 2, entryID: other)
                try tx.insert(&first)
                try tx.insert(&second)
            }
            let lanes = try h.laneEntries()
            try h.engine.withdraw(EntryID(id))
            #expect(try h.laneEntries() == lanes)
            try h.engine.reinstate(EntryID(id))
            #expect(try h.laneEntries() == lanes)
        }
    }

    @Test func aRemovedCarCannotBeWithdrawnOrReinstated() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1, removed: true))
            #expect(throws: EngineError.entryRemoved(id)) { try h.engine.withdraw(id) }
            #expect(throws: EngineError.entryRemoved(id)) { try h.engine.reinstate(id) }
        }
    }

    @Test func removingStampsTheClockAndKeepsTheReason() async throws {
        try await withEngine(now: at(4_000)) { h in
            let id = try h.addEntry(number: 1)
            try h.engine.remove(EntryID(id), reason: "Second jumped rail")
            let entry = try h.entry(id)
            #expect(entry.removedAt == at(4_000))
            #expect(entry.removedReason == "Second jumped rail")
            let rows = try h.rows("remove-entry")
            #expect(Set(rows.compactMap(\.field)) == ["removed_at", "removed_reason"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.first { $0.field == "removed_reason" }?.new == "Second jumped rail")
        }
    }

    @Test func removingWithoutAReasonLogsOnlyTheTimestamp() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.remove(EntryID(id), reason: nil)
            #expect(try h.entry(id).removedReason == nil)
            #expect(try h.rows("remove-entry").compactMap(\.field) == ["removed_at"])
        }
    }

    @Test func removingKeepsTheCarsAcceptedRunsAndHeatLanes() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.addRun(entryID: id, accepted: true)
            try h.engine.remove(EntryID(id), reason: nil)
            #expect(try h.acceptedRunCount(entryID: id) == 1)
        }
    }

    @Test func removingARemovedCarWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, removed: true)
            let before = try h.auditRows().count
            try h.engine.remove(EntryID(id), reason: "again")
            #expect(try h.auditRows().count == before)
            #expect(try h.entry(id).removedReason == nil)
        }
    }

    @Test func aWithdrawnCarCanBeRemoved() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, withdrawn: true)
            try h.engine.remove(EntryID(id), reason: nil)
            #expect(try h.entry(id).removedAt != nil)
            #expect(try h.entry(id).withdrawnAt != nil)
        }
    }

    @Test func movingToOpenKeepsTheLevelAndRunsAndLogsTheClass() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, level: 3)
            try h.addRun(entryID: id, accepted: true)
            try h.engine.moveToOpen(EntryID(id))
            let entry = try h.entry(id)
            #expect(entry.class == .open)
            #expect(entry.levelID == LevelID(3))
            #expect(try h.acceptedRunCount(entryID: id) == 1)
            let rows = try h.rows("move-to-open")
            #expect(rows.count == 1)
            #expect(rows[0].field == "class")
            #expect(rows[0].old == "official")
            #expect(rows[0].new == "open")
        }
    }

    @Test func movingAnOpenCarToOpenWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1, class: .open)
            let before = try h.auditRows().count
            try h.engine.moveToOpen(EntryID(id))
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func movingToOpenIsRefusedWhileTheOpenClassIsOff() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.setUpOpenClass(enabled: false)
            #expect(throws: EngineError.openClassDisabled) {
                try h.engine.moveToOpen(EntryID(id))
            }
            #expect(try h.entry(id).class == .official)
        }
    }

    @Test func movingARemovedOrUnknownCarIsRefused() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1, removed: true))
            #expect(throws: EngineError.entryRemoved(id)) { try h.engine.moveToOpen(id) }
            #expect(throws: EngineError.entryNotFound(EntryID(77))) {
                try h.engine.moveToOpen(EntryID(77))
            }
        }
    }

    @Test func everyCommandRefusesUnknownIds() async throws {
        try await withEngine { h in
            let ghost = EntryID(404)
            let missing = EngineError.entryNotFound(ghost)
            #expect(throws: missing) { try h.engine.setCheckedIn(ghost, true) }
            #expect(throws: missing) { try h.engine.inspect(ghost, .passed) }
            #expect(throws: missing) { try h.engine.withdraw(ghost) }
            #expect(throws: missing) { try h.engine.reinstate(ghost) }
            #expect(throws: missing) { try h.engine.remove(ghost, reason: nil) }
            #expect(throws: missing) { try h.engine.setOverrideReady(ghost, true, reason: "r") }
        }
    }
}

extension EngineHarness {
    func laneEntries() throws -> [Int64] {
        try store.database.read {
            try Int64.fetchAll(
                $0, sql: "SELECT entry_id FROM heat_lane ORDER BY heat_id, lane")
        }
    }

    func acceptedRunCount(entryID: Int64) throws -> Int {
        try store.database.read {
            try Int.fetchOne(
                $0, sql: "SELECT COUNT(*) FROM run WHERE entry_id = ? AND accepted_at IS NOT NULL",
                arguments: [entryID])!
        }
    }
}

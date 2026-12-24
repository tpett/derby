import Foundation
import GRDB
import Testing

@testable import DerbyStore

private struct Boom: Error {}

struct PerformTests {
    @Test func insertLeavesAnAuditRowWithCommandAndTime() throws {
        try withStore { store in
            let id = try store.perform("add-level", at: at(42)) { tx in
                var level = LevelRecord(name: "Scouts", sortOrder: 9)
                return try tx.insert(&level)
            }
            let rows = try store.database.read { try AuditEntryRecord.fetchAll($0) }
            #expect(rows.count == 1)
            #expect(rows[0].command == "add-level")
            #expect(rows[0].at == at(42))
            #expect(rows[0].entity == "level")
            #expect(rows[0].entityID == id)
        }
    }

    @Test func updateWritesTheChangeAndOneAuditRowPerFieldDiff() throws {
        try withStore { store in
            try store.perform("edit-event", at: at(7)) { tx in
                let event = EventRecord(title: "Spring", troopLine: "Troop 1")
                try tx.update(
                    event,
                    changes: [
                        FieldChange(field: "title", old: "", new: "Spring"),
                        FieldChange(field: "troop_line", old: nil, new: "Troop 1"),
                    ], reason: "typo")
            }
            let (event, rows) = try store.database.read { db in
                (try EventRecord.fetchOne(db), try AuditEntryRecord.fetchAll(db))
            }
            #expect(event?.title == "Spring")
            #expect(rows.map(\.field) == ["title", "troop_line"])
            #expect(rows.map(\.old) == ["", nil])
            #expect(rows.map(\.new) == ["Spring", "Troop 1"])
            #expect(rows.allSatisfy { $0.entity == "event" && $0.entityID == 1 })
            #expect(rows.allSatisfy { $0.reason == "typo" && $0.at == at(7) })
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func updateWithoutFieldChangesThrowsAndChangesNothing() throws {
        try withStore { store in
            #expect(throws: AuditError.noFieldChanges) {
                try store.perform("edit-event", at: at(1)) { tx in
                    try tx.update(EventRecord(title: "Sneaky"), changes: [], reason: nil)
                }
            }
            let (event, audits) = try store.database.read { db in
                (try EventRecord.fetchOne(db), try AuditEntryRecord.fetchCount(db))
            }
            #expect(event?.title == "")
            #expect(audits == 0)
        }
    }

    @Test func updateOfAMissingRowThrowsAndAuditsNothing() throws {
        try withStore { store in
            #expect(throws: DatabaseError.self) {
                try store.perform("edit-level", at: at(1)) { tx in
                    let ghost = LevelRecord(id: 9999, name: "Ghost", sortOrder: 1)
                    try tx.update(
                        ghost, changes: [FieldChange(field: "name", old: "x", new: "Ghost")],
                        reason: nil)
                }
            }
            let audits = try store.database.read { try AuditEntryRecord.fetchCount($0) }
            #expect(audits == 0)
        }
    }

    @Test func updateOfARecordWithoutARowIDThrows() throws {
        try withStore { store in
            #expect(throws: AuditError.missingRowID) {
                try store.perform("edit-level", at: at(1)) { tx in
                    try tx.update(
                        LevelRecord(name: "New", sortOrder: 1),
                        changes: [FieldChange(field: "name", old: nil, new: "New")], reason: nil)
                }
            }
        }
    }

    @Test func deleteRemovesTheRowAndAuditsIt() throws {
        try withStore { store in
            let id = try store.perform("add-level", at: at(1)) { tx in
                var level = LevelRecord(name: "Temp", sortOrder: 50)
                return try tx.insert(&level)
            }
            try store.perform("remove-level", at: at(2)) { tx in
                try tx.delete(LevelRecord(id: id, name: "Temp", sortOrder: 50), reason: "mistake")
            }
            let (levels, rows) = try store.database.read { db in
                (
                    try LevelRecord.filter(Column("name") == "Temp").fetchCount(db),
                    try AuditEntryRecord.filter(Column("command") == "remove-level").fetchAll(db)
                )
            }
            #expect(levels == 0)
            #expect(rows.count == 1)
            #expect(rows[0].entity == "level")
            #expect(rows[0].entityID == id)
            #expect(rows[0].reason == "mistake")
        }
    }

    @Test func fetchesInsideACommandSeeItsOwnUncommittedWrites() throws {
        try withStore { store in
            let names = try store.perform("add-level", at: at(1)) { tx in
                var level = LevelRecord(name: "Seen", sortOrder: 70)
                try tx.insert(&level)
                return try tx.fetchAll(LevelRecord.filter(Column("name") == "Seen")).map(\.name)
            }
            #expect(names == ["Seen"])
        }
    }

    @Test func nestedPerformThrowsAndTheOuterCommandRollsBack() throws {
        try withStore { store in
            #expect(throws: AuditError.nestedCommand) {
                try store.perform("outer", at: at(1)) { tx in
                    var level = LevelRecord(name: "Outer", sortOrder: 80)
                    try tx.insert(&level)
                    try store.perform("inner", at: at(2)) { _ in }
                }
            }
            let (levels, audits) = try store.database.read { db in
                (
                    try LevelRecord.filter(Column("name") == "Outer").fetchCount(db),
                    try AuditEntryRecord.fetchCount(db)
                )
            }
            #expect(levels == 0)
            #expect(audits == 0)
        }
    }

    @Test func performOnAnotherStoreInsideACommandIsAllowed() throws {
        try withStore { outer in
            try withStore { other in
                try outer.perform("outer", at: at(1)) { _ in
                    try other.perform("other", at: at(1)) { tx in
                        var level = LevelRecord(name: "Other", sortOrder: 90)
                        try tx.insert(&level)
                    }
                }
                let audits = try other.database.read { try AuditEntryRecord.fetchCount($0) }
                #expect(audits == 1)
            }
        }
    }

    @Test func performIsUsableAgainAfterANestedFailure() throws {
        try withStore { store in
            _ = try? store.perform("outer", at: at(1)) { _ in
                try store.perform("inner", at: at(1)) { _ in }
            }
            try store.perform("after", at: at(2)) { tx in
                var level = LevelRecord(name: "After", sortOrder: 95)
                try tx.insert(&level)
            }
            let audits = try store.database.read { try AuditEntryRecord.fetchCount($0) }
            #expect(audits == 1)
        }
    }

    @Test func everyRowOfOneCommandSharesOneGroupID() throws {
        try withStore { store in
            try store.perform("add-levels", at: at(1)) { tx in
                for n in 0..<3 {
                    var level = LevelRecord(name: "L\(n)", sortOrder: 10 + n)
                    try tx.insert(&level)
                }
            }
            let rows = try store.database.read { try AuditEntryRecord.fetchAll($0) }
            #expect(rows.count == 3)
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.allSatisfy { !$0.groupID.isEmpty })
        }
    }

    @Test func separateCommandsGetSeparateGroupIDs() throws {
        try withStore { store in
            for n in 0..<2 {
                try store.perform("add-level", at: at(1)) { tx in
                    var level = LevelRecord(name: "L\(n)", sortOrder: 10 + n)
                    try tx.insert(&level)
                }
            }
            let rows = try store.database.read { try AuditEntryRecord.fetchAll($0) }
            #expect(Set(rows.map(\.groupID)).count == 2)
        }
    }

    @Test func explicitGroupIDIsUsed() throws {
        try withStore { store in
            try store.perform("add-level", at: at(1), groupID: "g-1") { tx in
                var level = LevelRecord(name: "L", sortOrder: 10)
                try tx.insert(&level)
            }
            let rows = try store.database.read { try AuditEntryRecord.fetchAll($0) }
            #expect(rows.map(\.groupID) == ["g-1"])
        }
    }

    @Test func thrownErrorLeavesNoChangeAndNoAudit() throws {
        try withStore { store in
            #expect(throws: Boom.self) {
                try store.perform("add-levels", at: at(1)) { tx in
                    var first = LevelRecord(name: "L0", sortOrder: 10)
                    try tx.insert(&first)
                    var second = LevelRecord(name: "L1", sortOrder: 11)
                    try tx.insert(&second)
                    throw Boom()
                }
            }
            let (levels, audits) = try store.database.read { db in
                (
                    try LevelRecord.filter(Column("name") == "L0").fetchCount(db),
                    try AuditEntryRecord.fetchCount(db)
                )
            }
            #expect(levels == 0)
            #expect(audits == 0)
        }
    }

    @Test func databaseFailurePartWayLeavesNothing() throws {
        try withStore { store in
            let levelCount = try store.database.read { try LevelRecord.fetchCount($0) }
            #expect(throws: DatabaseError.self) {
                try store.perform("add-entries", at: at(1)) { tx in
                    var level = LevelRecord(name: "Extra", sortOrder: 10)
                    try tx.insert(&level)
                    var clash = LevelRecord(id: 5000, name: "Clash", sortOrder: 11)
                    try tx.insert(&clash)
                    var again = LevelRecord(id: 5000, name: "Again", sortOrder: 12)
                    try tx.insert(&again)
                }
            }
            let (levels, audits) = try store.database.read { db in
                (try LevelRecord.fetchCount(db), try AuditEntryRecord.fetchCount(db))
            }
            #expect(levels == levelCount)
            #expect(audits == 0)
        }
    }

    @Test func failedCommandDoesNotBlockTheNextOne() throws {
        try withStore { store in
            _ = try? store.perform("bad", at: at(1)) { _ in throw Boom() }
            try store.perform("good", at: at(2)) { tx in
                var level = LevelRecord(name: "L", sortOrder: 10)
                try tx.insert(&level)
            }
            let rows = try store.database.read { try AuditEntryRecord.fetchAll($0) }
            #expect(rows.map(\.command) == ["good"])
        }
    }

    @Test func commandThatChangesNothingWritesNoAuditRow() throws {
        try withStore { store in
            try store.perform("noop", at: at(1)) { _ in }
            let count = try store.database.read { try AuditEntryRecord.fetchCount($0) }
            #expect(count == 0)
        }
    }

    @Test func returnsTheBodyResult() throws {
        try withStore { store in
            let result = try store.perform("noop", at: at(1)) { _ in 7 }
            #expect(result == 7)
        }
    }
}

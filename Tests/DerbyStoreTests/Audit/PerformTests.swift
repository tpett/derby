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

    @Test func recordedFieldChangeIsStoredVerbatim() throws {
        try withStore { store in
            try store.perform("edit-event", at: at(1)) { tx in
                try tx.record(
                    entity: "event", entityID: 1, field: "title", old: "", new: "Spring",
                    reason: "typo")
            }
            let row = try #require(try store.database.read { try AuditEntryRecord.fetchOne($0) })
            #expect(row.field == "title")
            #expect(row.old == "")
            #expect(row.new == "Spring")
            #expect(row.reason == "typo")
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
                    try tx.record(
                        entity: "level", entityID: nil, field: "x", old: nil, new: "y",
                        reason: nil)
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
                    try tx.db.execute(sql: "INSERT INTO no_such_table DEFAULT VALUES")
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

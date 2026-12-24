import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct EventPackageTests {
    @Test func createBuildsTheFolderLayout() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("Spring 2027.derby")
            let store = try EventStore.create(at: folder)
            defer { try? store.close() }
            var isDirectory: ObjCBool = false
            let fm = FileManager.default
            #expect(fm.fileExists(atPath: store.databaseURL.path))
            #expect(fm.fileExists(atPath: store.photosFolder.path, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
            #expect(fm.fileExists(atPath: store.brandingFolder.path, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
            #expect(store.databaseURL.lastPathComponent == "event.sqlite")
            #expect(store.photosFolder.lastPathComponent == "photos")
            #expect(store.brandingFolder.lastPathComponent == "branding")
        }
    }

    @Test func databaseRunsInWALMode() throws {
        try withStore { store in
            let mode = try store.database.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }
            #expect(mode == "wal")
        }
    }

    @Test func foreignKeysAreEnforced() throws {
        try withStore { store in
            let on = try store.database.read { try Int.fetchOne($0, sql: "PRAGMA foreign_keys") }
            #expect(on == 1)
        }
    }

    @Test func createRefusesAnExistingFolder() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("a.derby")
            try EventStore.create(at: folder).close()
            #expect(throws: EventStoreError.self) { try EventStore.create(at: folder) }
        }
    }

    @Test func openRefusesAFolderWithoutADatabase() throws {
        try withTemporaryFolder { root in
            let missing = root.appendingPathComponent("missing.derby")
            #expect(throws: EventStoreError.self) { try EventStore.open(at: missing) }
            #expect(!FileManager.default.fileExists(atPath: missing.path))

            let empty = root.appendingPathComponent("empty.derby")
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
            #expect(throws: EventStoreError.self) { try EventStore.open(at: empty) }
            #expect(
                !FileManager.default.fileExists(
                    atPath: empty.appendingPathComponent("event.sqlite").path))
        }
    }

    @Test func createCloseReopenKeepsData() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("e.derby")
            let store = try EventStore.create(at: folder)
            try store.database.write { db in
                var event = try #require(try EventRecord.fetchOne(db))
                event.title = "Spring 2027"
                try event.update(db)
                var level = LevelRecord(name: "Scouts", sortOrder: 9)
                try level.insert(db)
            }
            try store.close()

            let reopened = try EventStore.open(at: folder)
            defer { try? reopened.close() }
            try reopened.database.read { db in
                let title = try EventRecord.fetchOne(db)?.title
                let scouts = try LevelRecord.filter(Column("name") == "Scouts").fetchCount(db)
                #expect(title == "Spring 2027")
                #expect(scouts == 1)
            }
            let mode = try reopened.database.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }
            #expect(mode == "wal")
        }
    }

    @Test func newEventIsSeededWithSingletonsAndDefaultLevels() throws {
        try withStore { store in
            try store.database.read { db in
                #expect(try EventRecord.fetchCount(db) == 1)
                #expect(try SettingsRecord.fetchOne(db)?.settings == Settings())
                #expect(try DisplayStateRecord.fetchCount(db) == 1)
                let names = try LevelRecord.order(Column("sort_order")).fetchAll(db).map(\.name)
                #expect(names == ["Foxes", "Hawks", "Mountain Lions", "Navigators", "Adventurers"])
            }
        }
    }

    @Test func singletonTablesRejectASecondRow() throws {
        try withStore { store in
            for table in ["event", "settings", "display_state"] {
                #expect(throws: DatabaseError.self) {
                    try store.database.write { db in
                        try db.execute(sql: "INSERT INTO \(table) (id) VALUES (2)")
                    }
                }
            }
        }
    }

    @Test func schemaCoversEveryEntityAndNoSupersededColumn() throws {
        try withStore { store in
            try store.database.read { db in
                let tables = Set(
                    try String.fetchAll(
                        db,
                        sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
                    ))
                let expected: Set<String> = [
                    "event", "settings", "level", "entry", "photo", "heat", "heat_lane", "run",
                    "schedule", "judge", "vote", "award_ruling", "display_state", "audit_entry",
                    "timer_log",
                ]
                #expect(expected.isSubset(of: tables))
                for table in expected {
                    let columns = try db.columns(in: table).map(\.name)
                    #expect(!columns.contains("superseded_at"))
                }
            }
        }
    }

    @Test func reopeningDoesNotReapplyTheMigration() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("e.derby")
            try EventStore.create(at: folder).close()
            let reopened = try EventStore.open(at: folder)
            defer { try? reopened.close() }
            try reopened.database.read { db in
                #expect(try LevelRecord.fetchCount(db) == 5)
                let applied = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
                #expect(applied == ["v1"])
            }
        }
    }
}

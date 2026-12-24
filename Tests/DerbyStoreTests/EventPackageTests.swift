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

    @Test func createSeedsTheDefaultTroopLine() throws {
        try withStore { store in
            let event = try store.database.read { try EventRecord.fetchOne($0) }
            #expect(EventStore.defaultTroopLine == "Troop TX-2456")
            #expect(event?.troopLine == EventStore.defaultTroopLine)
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
        let settingsColumns = """
            lane_count, grouping, drop_slowest, weight_limit, awards_per_level, merge_body_types,
            merge_levels, open_class_enabled, champion_enabled, finalists_per_level, show_photos,
            standings_top_n, stage_and_arm, auto_show_result, result_seconds, standings_seconds,
            backup_folder, camera_device, timer_settings, display_settings
            """
        let inserts = [
            "INSERT INTO event (id, title) VALUES (2, 'second')",
            "INSERT INTO settings (id, \(settingsColumns)) SELECT 2, \(settingsColumns) FROM settings",
            "INSERT INTO display_state (id, scene) VALUES (2, 'welcome')",
        ]
        try withStore { store in
            for sql in inserts {
                do {
                    try store.database.write { try $0.execute(sql: sql) }
                    Issue.record("insert of a second row succeeded: \(sql)")
                } catch let error as DatabaseError {
                    #expect(error.extendedResultCode == .SQLITE_CONSTRAINT_CHECK)
                }
            }
            try store.database.read { db in
                for table in ["event", "settings", "display_state"] {
                    let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                    #expect(count == 1)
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
                #expect(
                    applied == [
                        "v1", "car-number-nullable", "welcome-times-text", "entry-discarded-jumped-rails",
                        "run-off-rounds", "interrupted-heat-notice",
                    ])
            }
        }
    }

    @Test func openRefusesAnEventMigratedByANewerVersion() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("newer.derby")
            try EventStore.create(at: folder).close()
            let pool = try DatabasePool(path: folder.appendingPathComponent("event.sqlite").path)
            try pool.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')") }
            try pool.close()
            #expect(throws: EventStoreError.newerSchema(folder, unknown: ["v999"])) {
                try EventStore.open(at: folder)
            }
        }
    }

    @Test func openStillAcceptsAnEventAtTheCurrentSchema() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("current.derby")
            try EventStore.create(at: folder).close()
            let store = try EventStore.open(at: folder)
            try store.close()
        }
    }
}

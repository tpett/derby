import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct CarNumberMigrationTests {
    private func upgradedFromV1(
        _ body: (_ db: Database, _ before: [Row], _ columnsBefore: [String]) throws -> Void
    ) throws {
        let queue = try DatabaseQueue()
        let migrator = EventSchema.migrator
        try migrator.migrate(queue, upTo: "v1")
        let (before, columns) = try queue.write { db -> ([Row], [String]) in
            try db.execute(
                sql: """
                    INSERT INTO entry (id, racer_name, car_name, car_number, class, body_type, checked_in, weight, removed_at, removed_reason)
                    VALUES (1, 'A', 'a', 7, 'open', 'wood', 1, 450, NULL, NULL),
                           (2, 'B', 'b', 8, 'open', 'printed', 0, NULL, 99, 'why');
                    INSERT INTO photo (entry_id, original_file) VALUES (1, 'p.jpg');
                    INSERT INTO heat (id, stage, group_key, sequence, kind, counts, status)
                        VALUES (1, 'main', 'all', 1, 'scheduled', 1, 'done');
                    INSERT INTO heat_lane (heat_id, lane, entry_id) VALUES (1, 1, 1), (1, 2, 2);
                    INSERT INTO run (heat_id, attempt, lane, entry_id, time_us, outcome, source, accepted_at)
                        VALUES (1, 1, 1, 1, 3000000, 'finished', 'manual', 5);
                    """)
            return (
                try Row.fetchAll(db, sql: "SELECT * FROM entry ORDER BY id"),
                try db.columns(in: "entry").map(\.name)
            )
        }
        try migrator.migrate(queue, upTo: "car-number-nullable")
        try queue.write { db in try body(db, before, columns) }
    }

    @Test func v1AloneKeepsTheNumberRequired() throws {
        let queue = try DatabaseQueue()
        try EventSchema.migrator.migrate(queue, upTo: "v1")
        try queue.read { db in
            let column = try db.columns(in: "entry").first { $0.name == "car_number" }
            #expect(column?.isNotNull == true)
        }
    }

    @Test func theRebuildKeepsEveryExistingRowAndColumn() throws {
        try upgradedFromV1 { db, before, columns in
            let after = try Row.fetchAll(db, sql: "SELECT * FROM entry ORDER BY id")
            #expect(after == before)
            #expect(try db.columns(in: "entry").map(\.name) == columns)
        }
    }

    @Test func theRebuildKeepsChildRowsAndForeignKeys() throws {
        try upgradedFromV1 { db, _, _ in
            for table in ["photo", "heat_lane", "run"] {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                #expect(count != 0)
                let targets = try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(\(table))")
                    .map { $0["table"] as String }
                #expect(targets.contains("entry"))
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(throws: DatabaseError.self) {
                try db.inSavepoint {
                    try db.execute(
                        sql: "INSERT INTO heat_lane (heat_id, lane, entry_id) VALUES (1, 3, 999)")
                    return .commit
                }
            }
        }
    }

    @Test func noScratchTableIsLeftBehindAndTheNumberStaysUnique() throws {
        try upgradedFromV1 { db, _, _ in
            let tables = try String.fetchAll(
                db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'entry%'"
            )
            #expect(tables == ["entry"])
            let uniqueColumns = try Row.fetchAll(db, sql: "PRAGMA index_list(entry)")
                .filter { ($0["unique"] as Int) == 1 }
                .flatMap { index in
                    try Row.fetchAll(db, sql: "PRAGMA index_info(\(index["name"] as String))")
                        .map { $0["name"] as String }
                }
            #expect(uniqueColumns == ["car_number"])
        }
    }

    @Test func afterTheRebuildNumbersMayBeMissingButNotNonPositiveOrDuplicate() throws {
        try upgradedFromV1 { db, _, _ in
            try db.execute(
                sql:
                    "INSERT INTO entry (racer_name, car_name, class, body_type) VALUES ('C', 'c', 'open', 'wood'), ('D', 'd', 'open', 'wood')"
            )
            let ids = try Int64.fetchAll(db, sql: "SELECT id FROM entry ORDER BY id")
            #expect(ids == [1, 2, 3, 4])
            for number in ["0", "-3", "7"] {
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        try db.execute(
                            sql:
                                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type) VALUES ('E', 'e', \(number), 'open', 'wood')"
                        )
                        return .commit
                    }
                }
            }
        }
    }

    @Test func theOfficialNeedsLevelRuleSurvivesTheRebuild() throws {
        try upgradedFromV1 { db, _, _ in
            #expect(throws: DatabaseError.self) {
                try db.inSavepoint {
                    try db.execute(
                        sql:
                            "INSERT INTO entry (racer_name, car_name, class, body_type) VALUES ('E', 'e', 'official', 'wood')"
                    )
                    return .commit
                }
            }
        }
    }
}

import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct InterruptedHeatNoticeStoreTests {
    private func plant(_ store: EventStore, heat: Int64 = 7, pending: Bool = true) throws {
        try store.perform("restore-interrupted-heat", at: at(10)) { tx in
            try tx.replaceInterruptedHeatNotice(
                with: InterruptedHeatNoticeRecord(heatID: heat, hadPendingResult: pending))
        }
    }

    @Test func upgradingAnEventFromBeforeTheMigrationKeepsItsDataAndHasNoNotice() throws {
        let queue = try DatabaseQueue()
        let migrator = EventSchema.migrator
        try migrator.migrate(queue, upTo: "run-off-rounds")
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO event (id, title) VALUES (1, 'Kept');
                    INSERT INTO entry (id, racer_name, car_name, car_number, class, body_type)
                        VALUES (1, 'A', 'a', 7, 'open', 'wood');
                    INSERT INTO heat (id, stage, group_key, sequence, kind, counts, status)
                        VALUES (1, 'main', 'all', 1, 'scheduled', 1, 'armed');
                    """)
        }
        try migrator.migrate(queue)
        let counts = try queue.read { db in
            (
                try String.fetchOne(db, sql: "SELECT title FROM event"),
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM entry"),
                try String.fetchOne(db, sql: "SELECT status FROM heat"),
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM interrupted_heat_notice")
            )
        }
        #expect(counts.0 == "Kept")
        #expect(counts.1 == 1)
        #expect(counts.2 == "armed")
        #expect(counts.3 == 0)
    }

    @Test func theNoticeTableHoldsOneRowOnly() throws {
        try withTemporaryFolder { root in
            let store = try EventStore.create(at: root.appendingPathComponent("e.derby"))
            defer { try? store.close() }
            try plant(store)
            try store.database.write { db in
                #expect(throws: DatabaseError.self) {
                    try db.execute(
                        sql: "INSERT INTO interrupted_heat_notice VALUES (2, 1, 0)")
                }
                #expect(throws: DatabaseError.self) {
                    try db.execute(
                        sql: "INSERT INTO interrupted_heat_notice VALUES (1, 1, 0)")
                }
            }
        }
    }

    @Test func anUnacknowledgedNoticeSurvivesBackupAndRestore() throws {
        try withBackupFixture { store, destination, root in
            try plant(store, heat: 4, pending: false)
            let report = try store.backup(to: destination, at: at(hour))
            let target = root.appendingPathComponent("restored.derby")
            try report.snapshot.restore(to: target)
            let restored = try EventStore.open(at: target)
            defer { try? restored.close() }
            #expect(
                try restored.interruptedHeatNotice()
                    == InterruptedHeatNoticeRecord(heatID: 4, hadPendingResult: false))
        }
    }

    @Test func anUnacknowledgedNoticeSurvivesAnEventExport() throws {
        try withBackupFixture { store, _, root in
            try plant(store, heat: 9, pending: true)
            let target = root.appendingPathComponent("Export.derby")
            try store.exportEvent(to: target)
            let copy = try EventStore.open(at: target)
            defer { try? copy.close() }
            #expect(
                try copy.interruptedHeatNotice()
                    == InterruptedHeatNoticeRecord(heatID: 9, hadPendingResult: true))
        }
    }
}

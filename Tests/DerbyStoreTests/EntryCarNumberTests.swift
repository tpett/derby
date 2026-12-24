import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct EntryCarNumberTests {
    private func insert(_ db: Database, number: String) throws {
        try db.execute(
            sql:
                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type) VALUES ('R', 'C', \(number), 'open', 'wood')"
        )
    }

    @Test func manyEntriesMayBeUnnumbered() throws {
        try withStore { store in
            try store.database.write { db in
                try insert(db, number: "NULL")
                try insert(db, number: "NULL")
                let count = try Int.fetchOne(
                    db, sql: "SELECT COUNT(*) FROM entry WHERE car_number IS NULL")
                #expect(count == 2)
            }
        }
    }

    @Test(arguments: ["0", "-1", "-40"]) func aPresentNumberMustBePositive(number: String) throws {
        try withStore { store in
            try store.database.write { db in
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        try insert(db, number: number)
                        return .commit
                    }
                }
            }
        }
    }

    @Test func aPresentNumberIsStillUnique() throws {
        try withStore { store in
            try store.database.write { db in
                try insert(db, number: "5")
                #expect(throws: DatabaseError.self) {
                    try db.inSavepoint {
                        try insert(db, number: "5")
                        return .commit
                    }
                }
            }
        }
    }
}

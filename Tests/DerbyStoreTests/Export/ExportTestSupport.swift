import Foundation

@testable import DerbyStore

/// Adds a numbered Foxes car (level 1) and one accepted heat per lane with the given times.
@discardableResult
func addRacedCar(
    _ store: EventStore, number: Int?, name: String, times: [Int], level: Int? = 1,
    racerClass: String = "official"
) throws -> Int64 {
    try store.database.write { db in
        try db.execute(
            sql: """
                INSERT INTO entry (racer_name, car_name, car_number, level_id, class, body_type)
                VALUES (?, ?, ?, ?, ?, 'wood')
                """,
            arguments: [name, "Car of \(name)", number, level, racerClass])
        let entry = db.lastInsertedRowID
        for (index, time) in times.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO heat (stage, group_key, sequence, kind, counts, status)
                    VALUES ('main', 'official', ?, 'scheduled', 1, 'done')
                    """,
                arguments: [Int(entry) * 100 + index])
            try db.execute(
                sql: """
                    INSERT INTO run (heat_id, attempt, lane, entry_id, time_us, outcome, source, accepted_at)
                    VALUES (?, 1, ?, ?, ?, 'finished', 'timer', ?)
                    """,
                arguments: [db.lastInsertedRowID, index + 1, entry, time, 1_000 + index])
        }
        return entry
    }
}

func setLaneCount(_ store: EventStore, _ lanes: Int) throws {
    try store.database.write { try $0.execute(sql: "UPDATE settings SET lane_count = ?", arguments: [lanes]) }
}

func leftovers(in folder: URL, besides names: Set<String>) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !names.contains($0) }.sorted()
}

struct ExportBoom: Error {}

func failingHooks() -> ExportHooks {
    var hooks = ExportHooks()
    hooks.beforePublish = { _ in throw ExportBoom() }
    return hooks
}

import Foundation

@testable import DerbyStore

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

func addRunOff(
    _ store: EventStore, cars: [(entry: Int64, time: Int)], storedAsRound: Bool = true
) throws {
    try store.database.write { db in
        try db.execute(
            sql: """
                INSERT INTO heat (stage, group_key, sequence, kind, counts, status)
                VALUES ('runoff', 'runoff', 9000, 'scheduled', 0, 'done')
                """)
        let heat = db.lastInsertedRowID
        for (index, car) in cars.enumerated() {
            try db.execute(
                sql: "INSERT INTO heat_lane (heat_id, lane, entry_id) VALUES (?, ?, ?)",
                arguments: [heat, index + 1, car.entry])
            try db.execute(
                sql: """
                    INSERT INTO run (heat_id, attempt, lane, entry_id, time_us, outcome, source, accepted_at)
                    VALUES (?, 1, ?, ?, ?, 'finished', 'timer', 90000)
                    """,
                arguments: [heat, index + 1, car.entry, car.time])
        }
        guard storedAsRound else { return }
        try db.execute(
            sql: "INSERT INTO run_off_round (method, seed, created_at) VALUES ('judgeChoice', NULL, 1)")
        let round = db.lastInsertedRowID
        try db.execute(
            sql: "INSERT INTO run_off_round_heat (round_id, heat_id) VALUES (?, ?)",
            arguments: [round, heat])
        for car in cars {
            try db.execute(
                sql: "INSERT INTO run_off_round_entry (round_id, entry_id) VALUES (?, ?)",
                arguments: [round, car.entry])
        }
    }
}

@discardableResult
func savePhotoThroughStore(_ store: EventStore, number: Int) throws -> (original: String, crop: String) {
    let entry = try store.database.write { db -> Int64 in
        try db.execute(
            sql: """
                INSERT INTO entry (racer_name, car_name, car_number, class, body_type)
                VALUES ('R', 'C', ?, 'open', 'wood')
                """,
            arguments: [number])
        return db.lastInsertedRowID
    }
    let saved = try store.savePhoto(
        entryID: entry,
        imageData: makePNG(picture: UprightPicture(width: 1600, height: 996, left: 136, right: 136))
    ).record
    return (saved.originalFile, saved.cropFile!)
}

func setLogoLikeTheEngine(_ store: EventStore, token: String = "abc") throws -> String {
    let relative = "\(EventStore.brandingFolderName)/logo-\(token).png"
    try Data("logo".utf8).write(to: store.folder.appendingPathComponent(relative))
    try store.database.write { try $0.execute(sql: "UPDATE event SET logo_file = ?", arguments: [relative]) }
    return relative
}

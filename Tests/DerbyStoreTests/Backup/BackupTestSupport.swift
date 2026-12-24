import Foundation

@testable import DerbyStore

let minute: Int64 = 60 * 1_000_000
let hour: Int64 = 60 * minute

func writeFile(_ folder: URL, _ name: String, _ text: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appendingPathComponent(name))
}

func fileNames(_ folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}

private let carNumbers = Locked(0)

private final class Locked: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int
    init(_ value: Int) { self.value = value }
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

@discardableResult
func addPhoto(_ store: EventStore, _ original: String, crop: String? = nil, bytes: String = "bytes") throws -> Int64 {
    try writeFile(store.photosFolder, original, bytes)
    if let crop { try writeFile(store.photosFolder, crop, "crop of \(bytes)") }
    return try addPhotoRow(store, original, crop: crop)
}

@discardableResult
func addPhotoRow(_ store: EventStore, _ original: String, crop: String? = nil) throws -> Int64 {
    let number = carNumbers.next()
    return try store.database.write { db in
        try db.execute(
            sql:
                "INSERT INTO entry (racer_name, car_name, car_number, class, body_type) VALUES ('R', 'C', ?, 'open', 'wood')",
            arguments: [number])
        let entry = db.lastInsertedRowID
        try db.execute(
            sql: "INSERT INTO photo (entry_id, original_file, crop_file) VALUES (?, ?, ?)",
            arguments: [entry, original, crop])
        return db.lastInsertedRowID
    }
}

func setLogo(_ store: EventStore, _ name: String, bytes: String = "logo") throws {
    try writeFile(store.brandingFolder, name, bytes)
    try store.database.write { try $0.execute(sql: "UPDATE event SET logo_file = ?", arguments: [name]) }
}

func withBackupFixture<T>(_ body: (EventStore, BackupDestination, URL) throws -> T) throws -> T {
    try withTemporaryFolder { root in
        let store = try EventStore.create(at: root.appendingPathComponent("live.derby"))
        defer { try? store.close() }
        let destination = BackupDestination(folder: root.appendingPathComponent("Backups"))
        return try body(store, destination, root)
    }
}

func setTitle(_ store: EventStore, _ title: String) throws {
    try store.database.write { try $0.execute(sql: "UPDATE event SET title = ?", arguments: [title]) }
}

import Foundation
import SQLite3

struct SnapshotDatabaseError: Error, Equatable {
    let message: String
}

/// Opens a backup's database `immutable=1`, so reading never creates journal or WAL files in
/// the backup, and refuses a database with pending journal or WAL content that it would ignore.
final class SnapshotDatabase {
    private var handle: OpaquePointer?

    static func read<T>(_ file: URL, _ body: (SnapshotDatabase) throws -> T) throws -> T {
        let database = try SnapshotDatabase(file)
        defer { database.close() }
        return try body(database)
    }

    private init(_ file: URL) throws {
        for suffix in ["-wal", "-journal"] {
            let sidecar = file.path + suffix
            if let size = try? FileManager.default.attributesOfItem(atPath: sidecar)[.size] as? Int, size > 0 {
                throw SnapshotDatabaseError(message: "unapplied \(suffix) content")
            }
        }
        var components = URLComponents()
        components.scheme = "file"
        components.path = file.path
        components.percentEncodedQuery = "immutable=1"
        guard let uri = components.string else { throw SnapshotDatabaseError(message: "bad path") }
        let code = sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        guard code == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            close()
            throw SnapshotDatabaseError(message: message)
        }
    }

    private func close() {
        sqlite3_close(handle)
        handle = nil
    }

    func firstColumn(_ sql: String) throws -> [String?] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SnapshotDatabaseError(message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        var values: [String?] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                values.append(sqlite3_column_text(statement, 0).map { String(cString: $0) })
            case SQLITE_DONE:
                return values
            default:
                throw SnapshotDatabaseError(message: String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    func requireIntegrity() throws {
        let rows = try firstColumn("PRAGMA integrity_check")
        guard rows == ["ok"] else {
            throw SnapshotDatabaseError(message: rows.compactMap { $0 }.joined(separator: "; "))
        }
    }
}

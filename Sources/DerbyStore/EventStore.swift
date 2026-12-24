import DerbyCore
import Foundation
import GRDB

public enum EventStoreError: Error, Equatable {
    case alreadyExists(URL)
    case notAnEvent(URL)
    case invalidValue(column: String, value: String)
}

/// One event folder: `event.sqlite` in WAL mode beside `photos/` and `branding/`.
public final class EventStore: Sendable {
    public static let databaseFileName = "event.sqlite"
    public static let photosFolderName = "photos"
    public static let brandingFolderName = "branding"

    public let folder: URL
    public let database: DatabasePool

    public var databaseURL: URL { folder.appendingPathComponent(Self.databaseFileName) }
    public var photosFolder: URL {
        folder.appendingPathComponent(Self.photosFolderName, isDirectory: true)
    }
    public var brandingFolder: URL {
        folder.appendingPathComponent(Self.brandingFolderName, isDirectory: true)
    }

    private init(folder: URL, database: DatabasePool) {
        self.folder = folder
        self.database = database
    }

    /// Creates a new event folder with default levels and the singleton rows. Fails if the folder exists.
    public static func create(at folder: URL) throws -> EventStore {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.path) else { throw EventStoreError.alreadyExists(folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(
            at: folder.appendingPathComponent(photosFolderName, isDirectory: true),
            withIntermediateDirectories: false)
        try fm.createDirectory(
            at: folder.appendingPathComponent(brandingFolderName, isDirectory: true),
            withIntermediateDirectories: false)

        let database = try openDatabase(at: folder)
        try database.write { db in
            try EventRecord(title: "").insert(db)
            try SettingsRecord(settings: Settings()).insert(db)
            try DisplayStateRecord(scene: "welcome").insert(db)
            for level in Level.defaults {
                var record = LevelRecord(
                    name: level.name, sortOrder: level.sortOrder, enabled: level.enabled)
                try record.insert(db)
            }
        }
        return EventStore(folder: folder, database: database)
    }

    /// Opens an existing event folder and applies any pending migrations.
    public static func open(at folder: URL) throws -> EventStore {
        let file = folder.appendingPathComponent(databaseFileName)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw EventStoreError.notAnEvent(folder)
        }
        return EventStore(folder: folder, database: try openDatabase(at: folder))
    }

    public func close() throws {
        try database.close()
    }

    private static func openDatabase(at folder: URL) throws -> DatabasePool {
        let pool = try DatabasePool(path: folder.appendingPathComponent(databaseFileName).path)
        try EventSchema.migrator.migrate(pool)
        return pool
    }
}

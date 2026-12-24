import DerbyCore
import Foundation
import GRDB

public enum EventStoreError: Error, Equatable {
    case alreadyExists(URL)
    case notAnEvent(URL)
    case newerSchema(URL, unknown: [String])
    case invalidValue(column: String, value: String)
}

public final class EventStore: Sendable {
    public static let databaseFileName = "event.sqlite"
    public static let photosFolderName = "photos"
    public static let brandingFolderName = "branding"
    public static let defaultTroopLine = "Troop TX-2456"

    public let folder: URL
    public let database: DatabasePool

    public var databaseURL: URL { folder.appendingPathComponent(Self.databaseFileName) }
    public let photosFolder: URL
    public let brandingFolder: URL

    init(folder: URL, database: DatabasePool, photosFolder: URL? = nil, brandingFolder: URL? = nil) {
        self.folder = folder
        self.database = database
        self.photosFolder =
            photosFolder ?? folder.appendingPathComponent(Self.photosFolderName, isDirectory: true)
        self.brandingFolder =
            brandingFolder
            ?? folder.appendingPathComponent(Self.brandingFolderName, isDirectory: true)
    }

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
            try EventRecord(title: "", troopLine: defaultTroopLine).insert(db)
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

    public static func open(at folder: URL) throws -> EventStore {
        let file = folder.appendingPathComponent(databaseFileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else {
            do {
                _ = try fm.attributesOfItem(atPath: folder.path)
                _ = try fm.contentsOfDirectory(atPath: folder.path)
            } catch let error as NSError where error.isAccessDenied {
                throw error
            } catch {}
            throw EventStoreError.notAnEvent(folder)
        }
        return EventStore(folder: folder, database: try openDatabase(at: folder, rejectingNewer: true))
    }

    /// Leaves every committed row in `event.sqlite` and the write-ahead log empty, so the file
    /// can be copied on its own.
    public func moveWriteAheadLogIntoDatabase() throws {
        try database.writeWithoutTransaction { db in _ = try db.checkpoint(.truncate) }
    }

    public func close() throws {
        try database.close()
    }

    static func openDatabase(at folder: URL, rejectingNewer: Bool = false) throws -> DatabasePool {
        let pool = try DatabasePool(path: folder.appendingPathComponent(databaseFileName).path)
        let migrator = EventSchema.migrator
        if rejectingNewer {
            let unknown = try pool.read { db in
                try migrator.appliedIdentifiers(db).subtracting(migrator.migrations)
            }
            if !unknown.isEmpty {
                try? pool.close()
                throw EventStoreError.newerSchema(folder, unknown: unknown.sorted())
            }
        }
        try migrator.migrate(pool)
        return pool
    }
}

extension NSError {
    fileprivate var isAccessDenied: Bool {
        (domain == NSCocoaErrorDomain && code == NSFileReadNoPermissionError)
            || (domain == NSPOSIXErrorDomain && (code == Int(EACCES) || code == Int(EPERM)))
    }
}

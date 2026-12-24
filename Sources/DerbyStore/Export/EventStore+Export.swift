import DerbyCore
import Foundation
import GRDB

public enum ExportError: Error, Equatable {
    case destinationExists(URL)
}

extension ExportError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .destinationExists(let url): "\(url.path) already exists, so nothing was exported."
        }
    }

    public var recoverySuggestion: String? { "Choose a different name or folder." }
}

struct ExportHooks {
    var afterRead: () throws -> Void = {}
    var beforePublish: (URL) throws -> Void = { _ in }
}

extension EventStore {
    /// The CSV opens in Excel and Numbers: UTF-8 with a byte-order mark, so non-ASCII names read
    /// correctly, and CRLF records.
    static let csvByteOrderMark = Data([0xEF, 0xBB, 0xBF])

    /// Writes final results as CSV from one read snapshot. The file appears complete or not at
    /// all, and an existing file at `url` is never replaced.
    public func exportResultsCSV(to url: URL) throws {
        try exportResultsCSV(to: url, hooks: ExportHooks())
    }

    func exportResultsCSV(to url: URL, hooks: ExportHooks) throws {
        let rows = try database.read { db -> [[String]] in
            try ResultsCSV.rows(
                title: EventRecord.fetchOne(db)?.title ?? "",
                levels: LevelRecord.fetchAll(db).map(\.level),
                entries: EntryRecord.fetchAll(db).map(\.entry),
                runs: RunRecord.fetchAll(db).map(\.run),
                heats: HeatRecord.fetchAll(db).map(\.heat),
                settings: SettingsRecord.fetchOne(db)?.settings ?? Settings())
        }
        try hooks.afterRead()

        let staging = Self.stagingURL(beside: url)
        let fm = FileManager.default
        guard fm.createFile(atPath: staging.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: staging.path])
        }
        do {
            let handle = try FileHandle(forWritingTo: staging)
            defer { try? handle.close() }
            var buffer = Self.csvByteOrderMark
            for row in rows {
                buffer.append(Data(CSV.record(row).utf8))
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            try handle.write(contentsOf: buffer)
            try handle.synchronize()
            try hooks.beforePublish(staging)
            try Self.publishWithoutReplacing(staging, as: url)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    /// Writes the whole event as one `.derby` package: a consistent database snapshot plus exactly
    /// the photos and logo it references. It opens like any event and is never written over an
    /// existing item at `url`.
    public func exportEvent(to url: URL) throws {
        try exportEvent(to: url, hooks: ExportHooks())
    }

    func exportEvent(to url: URL, hooks: ExportHooks) throws {
        let fm = FileManager.default
        let staging = Self.stagingURL(beside: url)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            let databaseFile = staging.appendingPathComponent(Self.databaseFileName)
            try database.writeWithoutTransaction { db in
                try db.execute(sql: "VACUUM INTO ?", arguments: [databaseFile.path])
            }
            try hooks.afterRead()

            let references = try BackupAssets.references(inSnapshotAt: databaseFile)
            for (folderName, source, names) in [
                (Self.photosFolderName, photosFolder, references.photos),
                (Self.brandingFolderName, brandingFolder, references.branding),
            ] {
                let folder = staging.appendingPathComponent(folderName, isDirectory: true)
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                for name in names {
                    let origin = try BackupAssets.validatedSource(named: name, in: source)
                    try fm.copyItem(at: origin, to: folder.appendingPathComponent(name))
                }
            }
            try hooks.beforePublish(staging)
            try Self.publishWithoutReplacing(staging, as: url)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    private static func stagingURL(beside url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".exporting-\(UUID().uuidString)")
    }

    private static func publishWithoutReplacing(_ staging: URL, as url: URL) throws {
        guard renamex_np(staging.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw ExportError.destinationExists(url) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

extension LevelRecord {
    fileprivate var level: Level {
        Level(id: id.map(LevelID.init), name: name, sortOrder: sortOrder, enabled: enabled)
    }
}

extension EntryRecord {
    fileprivate var entry: Entry {
        Entry(
            id: EntryID(id ?? 0), racerName: racerName, carName: carName, carNumber: carNumber,
            levelID: levelID, class: `class`, bodyType: bodyType, checkedIn: checkedIn,
            weight: weight, inspection: inspection, overrideReady: overrideReady,
            withdrawnAt: withdrawnAt?.date, removedAt: removedAt?.date, removedReason: removedReason)
    }
}

extension HeatRecord {
    fileprivate var heat: Heat {
        Heat(
            id: Int(id ?? 0), stage: stage, kind: kind, sequence: sequence, counts: counts,
            status: status)
    }
}

extension RunRecord {
    fileprivate var run: Run {
        Run(
            heatID: Int(heatID), attempt: attempt, lane: lane, entryID: EntryID(entryID),
            timeUs: timeUs, outcome: outcome, acceptedAt: acceptedAt?.microsecondsSinceEpoch)
    }
}

import DerbyCore
import DerbyStore
import Foundation
import GRDB

@testable import DerbyEngine

func at(_ micros: Int64) -> Timestamp { Timestamp(microsecondsSinceEpoch: micros) }

@MainActor
struct EngineHarness {
    let engine: RaceEngine
    let store: EventStore
    /// A temp folder outside the event, for source files such as logos.
    let scratch: URL

    func auditRows() throws -> [AuditEntryRecord] {
        try store.database.read { try AuditEntryRecord.order(Column("id")).fetchAll($0) }
    }

    func brandingFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.brandingFolder.path).sorted()
    }

    func eventRecord() throws -> EventRecord {
        try store.database.read { try EventRecord.fetchOne($0)! }
    }

    func settingsRecord() throws -> SettingsRecord {
        try store.database.read { try SettingsRecord.fetchOne($0)! }
    }

    @discardableResult
    func addEntry(
        number: Int, level: Int64? = 1, class racerClass: RacerClass = .official,
        removed: Bool = false, withdrawn: Bool = false
    ) throws -> Int64 {
        try store.perform("seed-entry", at: at(1)) { tx in
            var entry = EntryRecord(
                racerName: "Racer \(number)", carName: "Car \(number)", carNumber: number,
                levelID: racerClass == .open ? nil : level.map(LevelID.init), class: racerClass,
                bodyType: .wood)
            entry.removedAt = removed ? at(2) : nil
            entry.withdrawnAt = withdrawn ? at(2) : nil
            return try tx.insert(&entry)
        }
    }

    func addRun(entryID: Int64, accepted: Bool) throws {
        try store.perform("seed-run", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "all", sequence: 1, kind: .scheduled, counts: true,
                status: accepted ? .done : .running, scheduleID: nil)
            let heatID = try tx.insert(&heat)
            var run = RunRecord(
                heatID: heatID, attempt: 1, lane: 1, entryID: entryID, timeUs: 3_000_000,
                outcome: .finished, source: .manual, acceptedAt: accepted ? at(3) : nil)
            try tx.insert(&run)
        }
    }

    func setStoredLogoPath(_ path: String) throws {
        try store.perform("seed", at: at(1)) { tx in
            var event = EventRecord(title: "T")
            event.logoFile = path
            try tx.update(
                event, changes: [FieldChange(field: "logo_file", old: nil, new: path)], reason: nil)
        }
    }

    func startRacing() throws {
        let entry = try addEntry(number: 900)
        try addRun(entryID: entry, accepted: true)
    }

    func writeFile(_ name: String, _ data: Data) throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }
}

@MainActor
@discardableResult
func withEngine<T>(
    now: Timestamp = at(5_000),
    _ body: (EngineHarness) async throws -> T
) async throws -> T {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("derby-engine-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try EventStore.create(at: root.appendingPathComponent("Spring 2027.derby"))
    defer { try? store.close() }
    let scratch = root.appendingPathComponent("scratch", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let engine = try RaceEngine(store: store, clock: { now })
    return try await body(EngineHarness(engine: engine, store: store, scratch: scratch))
}

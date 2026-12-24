import AppKit
import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
struct SettingsFixture {
    let engine: RaceEngine
    let store: EventStore
    let scratch: URL

    func addEntry(number: Int, level: Int64? = 1, open: Bool = false) throws -> Int64 {
        try store.perform("seed-entry", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            var entry = EntryRecord(
                racerName: "Racer \(number)", carName: "Car \(number)", carNumber: number,
                levelID: open ? nil : level.map(LevelID.init), class: open ? .open : .official,
                bodyType: .wood)
            return try tx.insert(&entry)
        }
    }

    func startRacing() throws {
        let entry = try addEntry(number: 900)
        try store.perform("seed-run", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "all", sequence: 1, kind: .scheduled, counts: true,
                status: .done, scheduleID: nil)
            let heatID = try tx.insert(&heat)
            var run = RunRecord(
                heatID: heatID, attempt: 1, lane: 1, entryID: entry, timeUs: 3_000_000,
                outcome: .finished, source: .manual,
                acceptedAt: Timestamp(microsecondsSinceEpoch: 3))
            try tx.insert(&run)
        }
        try engine.reload()
    }

    func auditCount() throws -> Int { try store.auditEntries().count }

    func writeFile(_ name: String, _ data: Data) throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func pngData(width: Int = 4, height: Int = 4) throws -> Data {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}

@MainActor
func withSettingsFixture<T>(_ body: (SettingsFixture) async throws -> T) async throws -> T {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("derby-app-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try EventStore.create(at: root.appendingPathComponent("Spring 2027.derby"))
    defer { try? store.close() }
    let scratch = root.appendingPathComponent("scratch", isDirectory: true)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let engine = try RaceEngine(
        store: store, clock: { Timestamp(microsecondsSinceEpoch: 5_000) })
    return try await body(SettingsFixture(engine: engine, store: store, scratch: scratch))
}

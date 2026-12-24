import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

struct AcceptanceConfig: Sendable, CustomTestStringConvertible {
    enum Mode: Sendable { case simulator, typed }

    var mode: Mode
    var grouping: Grouping
    var laneCount: Int
    var scheduleSeed: UInt64 = 20_270_314

    var testDescription: String { "\(mode) \(grouping.rawValue) \(laneCount) lanes" }
}

/// One tick per call, so every stamped time is unique and ordered.
final class AcceptanceClock: @unchecked Sendable {
    private let lock = NSLock()
    private var tick: Int64 = 1_800_000_000_000_000

    func now() -> Timestamp {
        lock.lock()
        defer { lock.unlock() }
        tick += 1_000_000
        return Timestamp(microsecondsSinceEpoch: tick)
    }
}

/// An event on disk, driven only through engine commands, that can be closed and reopened or
/// replaced by a restored backup in the middle of the run.
@MainActor
final class AcceptanceEvent {
    let config: AcceptanceConfig
    let root: URL
    let destination: BackupDestination
    private(set) var folder: URL
    private(set) var store: EventStore
    private(set) var engine: RaceEngine
    private(set) var sim: SimulatorTimer?
    private let clock: AcceptanceClock
    private let scheduler = ManualScheduler()
    private var attachments = 0
    private var restores = 0

    var h: EngineHarness {
        EngineHarness(engine: engine, store: store, scratch: root)
    }

    private init(
        config: AcceptanceConfig, root: URL, clock: AcceptanceClock, store: EventStore,
        engine: RaceEngine
    ) {
        self.config = config
        self.clock = clock
        self.root = root
        self.folder = store.folder
        self.store = store
        self.engine = engine
        self.destination = BackupDestination(
            folder: root.appendingPathComponent("backups", isDirectory: true))
    }

    static func create(_ config: AcceptanceConfig) async throws -> AcceptanceEvent {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-acceptance-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try EventStore.create(at: root.appendingPathComponent("Spring 2027.derby"))
        let clock = AcceptanceClock()
        let engine = try RaceEngine(store: store, clock: { clock.now() })
        let event = AcceptanceEvent(
            config: config, root: root, clock: clock, store: store, engine: engine)
        try engine.updateSettings {
            $0.laneCount = config.laneCount
            $0.grouping = config.grouping
        }
        try await event.attach()
        return event
    }

    func cleanUp() async {
        await engine.waitForBackups()
        await engine.detachTimer()
        try? store.close()
        try? FileManager.default.removeItem(at: root)
    }

    private func attach() async throws {
        engine.backUpOnAcceptance(BackupCoordinator(store: store, destination: destination))
        guard config.mode == .simulator else { return }
        attachments += 1
        let timer = SimulatorTimer(
            configuration: .init(seed: 11 &+ UInt64(attachments), supportsForceEnd: true))
        sim = timer
        try await engine.attachTimer(timer, scheduler: scheduler)
    }

    /// A force quit: the process ends with the heat as it stood, and the next launch opens the folder.
    func reopen() async throws {
        await engine.waitForBackups()
        await engine.detachTimer()
        try store.close()
        try await adopt(try EventStore.open(at: folder))
    }

    /// Replaces the event with the newest backup, restored to a new folder.
    func restoreNewestBackup() async throws {
        await engine.waitForBackups()
        let snapshot = try #require(try destination.snapshots().last)
        restores += 1
        let target = root.appendingPathComponent("Restored \(restores).derby")
        try snapshot.restore(to: target)
        await engine.detachTimer()
        try store.close()
        folder = target
        try await adopt(try EventStore.open(at: target))
    }

    private func adopt(_ opened: EventStore) async throws {
        store = opened
        let clock = clock
        engine = try RaceEngine(store: opened, clock: { clock.now() })
        try await attach()
    }
}

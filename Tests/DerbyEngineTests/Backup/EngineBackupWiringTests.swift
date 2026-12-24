import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineBackupWiring")
struct EngineBackupWiringTests {
    private let folder = "/Volumes/Backup"

    private func configure(_ h: EngineHarness, folder: String?) throws {
        try h.engine.updateSettings { $0.backupFolder = folder }
    }

    private func acceptNext(_ h: EngineHarness, sequence: Int) async throws {
        let heat = try h.raceHeat(sequence: sequence)
        try await h.engine.stageHeat(heat.id)
        try h.engine.accept(heat: heat.id, typed: fourTyped)
    }

    @Test func acceptingAHeatBacksUpToTheFolderInEventSettingsAtTheAcceptTime() async throws {
        try await withEngine(now: at(6_000)) { h in
            let fakes = FakeCoordinators()
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try await acceptNext(h, sequence: 1)
            await h.engine.waitForBackups()
            let calls = await fakes.calls()
            #expect(
                calls == [
                    .init(
                        destination: BackupDestination(folder: URL(fileURLWithPath: folder, isDirectory: true)),
                        now: at(6_000))
                ])
            #expect(h.engine.backupStatus.lastSuccess == at(6_000))
            #expect(h.engine.backupStatus.failure == nil)
        }
    }

    @Test func withoutAFolderNothingIsBackedUpAndTheStatusSaysSo() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            let ticker = FakeTicker()
            h.engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)
            try await acceptNext(h, sequence: 1)
            ticker.fire()
            await h.engine.waitForBackups()
            #expect(await fakes.calls().isEmpty)
            #expect(h.engine.backupStatus.readiness == .notConfigured)
            #expect(throws: EngineError.backupNotConfigured) { try h.engine.backUpNow() }
        }
    }

    @Test func aFolderThatIsOrLiesInsideTheEventFolderIsRefused() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            let event = h.store.folder.path
            for path in [event, event + "/", event + "/backups", event + "/photos/../photos"] {
                try configure(h, folder: path)
                h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
                try await acceptNext(h, sequence: try h.rowCount("heat") + 1)
                await h.engine.waitForBackups()
                #expect(h.engine.backupStatus.readiness == .unusable(.backupInsideEvent))
                #expect(throws: EngineError.backupInsideEvent) { try h.engine.backUpNow() }
            }
            #expect(await fakes.calls().isEmpty)
        }
    }

    @Test func aLinkIntoTheEventFolderIsRefusedWhenTheBackupTriesToRun() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            let link = h.scratch.appendingPathComponent("alias")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: h.store.folder)
            try configure(h, folder: link.path)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            #expect(h.engine.backupStatus.readiness == .ready(BackupDestination(folder: link)))
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(h.engine.backupStatus.readiness == .unusable(.backupInsideEvent))
            #expect(h.engine.backupStatus.failure == nil)
            #expect(await fakes.calls().isEmpty)
            #expect(throws: EngineError.backupInsideEvent) { try h.engine.backUpNow() }
        }
    }

    @Test func aRelativeFolderIsUnusable() async throws {
        try await withEngine { h in
            try configure(h, folder: "relative/path")
            #expect(h.engine.backupStatus.readiness == .unusable(.invalidSetting(.backupFolder)))
        }
    }

    @Test func theTickerRunsEveryFiveMinutes() async throws {
        try await withEngine { h in
            let ticker = FakeTicker()
            h.engine.startBackups(ticker: ticker, makeCoordinator: FakeCoordinators().make)
            #expect(ticker.interval == Int64(300_000_000))
        }
    }

    @Test func aTickBacksUpOnlyWhenFiveMinutesPassedSinceTheLastBackup() async throws {
        try await withEngine { h in
            let clock = ClockBox(1_000_000)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let fakes = FakeCoordinators()
            let ticker = FakeTicker()
            try engine.updateSettings { $0.backupFolder = folder }
            engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)

            ticker.fire()
            await engine.waitForBackups()
            clock.advance(by: 60 * 1_000_000)
            ticker.fire()
            await engine.waitForBackups()
            clock.advance(by: 4 * 60 * 1_000_000)
            ticker.fire()
            await engine.waitForBackups()

            #expect(
                await fakes.calls().map(\.now) == [at(1_000_000), at(1_000_000 + 300_000_000)])
        }
    }

    @Test func aTickAfterAnAcceptedHeatBackupCountsFromThatBackup() async throws {
        try await withEngine { h in
            let clock = ClockBox(10_000_000)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let fakes = FakeCoordinators()
            let ticker = FakeTicker()
            try engine.updateSettings { $0.backupFolder = folder }
            engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)
            let heat = try h.raceHeat(.staged)
            try engine.accept(heat: heat.id, typed: fourTyped)
            await engine.waitForBackups()
            clock.advance(by: 4 * 60 * 1_000_000)
            ticker.fire()
            await engine.waitForBackups()
            #expect(await fakes.calls().count == 1)
        }
    }

    @Test func aTickWhileABackupIsStillRunningDoesNotStartAnother() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            let gate = OpenGate()
            fakes.gate = gate
            let ticker = FakeTicker()
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)
            try await acceptNext(h, sequence: 1)
            #expect(h.engine.backupStatus.isRunning)
            ticker.fire()
            await gate.open()
            await h.engine.waitForBackups()
            #expect(await fakes.calls().count == 1)
            #expect(!h.engine.backupStatus.isRunning)
        }
    }

    @Test func backUpNowIgnoresTheCadenceAndRunsAtOnce() async throws {
        try await withEngine(now: at(7_000)) { h in
            let fakes = FakeCoordinators()
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(await fakes.calls().count == 2)
            #expect(h.engine.backupStatus.lastSuccess == at(7_000))
        }
    }

    @Test func aFailureIsReportedInPlainWordsAndTheNextSuccessClearsIt() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            fakes.failure = BackupError.destinationBusy(URL(fileURLWithPath: folder))
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(
                h.engine.backupStatus.failure
                    == "Another backup to /Volumes/Backup is already running.")
            #expect(h.engine.backupStatus.lastSuccess == nil)

            await fakes.made[0].fail(with: nil)
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(h.engine.backupStatus.failure == nil)
            #expect(h.engine.backupStatus.lastSuccess != nil)
        }
    }

    @Test func aFailureKeepsTheLastSuccessTime() async throws {
        try await withEngine(now: at(9_000)) { h in
            let fakes = FakeCoordinators()
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            await fakes.made[0].fail(with: DiskFull())
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(h.engine.backupStatus.failure != nil)
            #expect(h.engine.backupStatus.lastSuccess == at(9_000))
        }
    }

    @Test func changingTheFolderMidEventBacksUpToTheNewOne() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            try configure(h, folder: "/Volumes/A")
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            try configure(h, folder: "/Volumes/B")
            try h.engine.backUpNow()
            await h.engine.waitForBackups()
            #expect(
                await fakes.calls().map(\.destination.folder.path) == ["/Volumes/A", "/Volumes/B"])
        }
    }

    @Test func stoppingStopsTheTickerAndRefusesNewBackupsWhileTheRunningOneCompletes() async throws {
        try await withEngine { h in
            let fakes = FakeCoordinators()
            let gate = OpenGate()
            fakes.gate = gate
            let ticker = FakeTicker()
            try configure(h, folder: folder)
            h.engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)
            try await acceptNext(h, sequence: 1)
            Task { await gate.open() }
            h.engine.stopBackups()
            await h.engine.waitForBackups()
            #expect(await fakes.made[0].finished == 1)
            #expect(!ticker.isRunning)
            #expect(!h.engine.backupStatus.isRunning)

            try await acceptNext(h, sequence: 2)
            await h.engine.waitForBackups()
            #expect(await fakes.calls().count == 1)
        }
    }

    @Test func startingAgainStopsThePreviousTicker() async throws {
        try await withEngine { h in
            let first = FakeTicker()
            h.engine.startBackups(ticker: first, makeCoordinator: FakeCoordinators().make)
            h.engine.startBackups(ticker: FakeTicker(), makeCoordinator: FakeCoordinators().make)
            #expect(!first.isRunning)
        }
    }

    @Test func anAcceptBetweenTicksRestartsTheFiveMinuteWaitFromThatBackup() async throws {
        try await withEngine { h in
            let minute: Int64 = 60 * 1_000_000
            let clock = ClockBox(0)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let fakes = FakeCoordinators()
            let ticker = VirtualTicker()
            try engine.updateSettings { $0.backupFolder = folder }
            engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)

            clock.advance(by: 4 * minute)
            ticker.advance(to: 4 * minute)
            let heat = try h.raceHeat(.staged)
            try engine.accept(heat: heat.id, typed: fourTyped)
            await engine.waitForBackups()

            for step: Int64 in [5, 8] {
                clock.advance(by: (step * minute) - clock.now.microsecondsSinceEpoch)
                ticker.advance(to: step * minute)
                await engine.waitForBackups()
            }
            #expect(await fakes.calls().map(\.now) == [at(4 * minute)])
            clock.advance(by: 9 * minute - clock.now.microsecondsSinceEpoch)
            ticker.advance(to: 9 * minute)
            await engine.waitForBackups()
            #expect(await fakes.calls().map(\.now) == [at(4 * minute), at(9 * minute)])
        }
    }

    private func acceptNext(_ engine: RaceEngine, _ h: EngineHarness, sequence: Int) async throws {
        let heat = try h.raceHeat(sequence: sequence)
        try await engine.stageHeat(heat.id)
        try engine.accept(heat: heat.id, typed: fourTyped)
    }

    @Test func twoQuickAcceptsEachWriteABackupOneAfterTheOtherToOneCoordinator() async throws {
        try await withEngine { h in
            let clock = ClockBox(1_000_000)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let fakes = FakeCoordinators()
            let gate = OpenGate()
            fakes.gate = gate
            try engine.updateSettings { $0.backupFolder = folder }
            engine.startBackups(ticker: FakeTicker(), makeCoordinator: fakes.make)
            try await acceptNext(engine, h, sequence: 1)
            clock.advance(by: 1_000_000)
            try await acceptNext(engine, h, sequence: 2)
            await gate.open()
            await engine.waitForBackups()
            #expect(await fakes.calls().map(\.now) == [at(1_000_000), at(2_000_000)])
            #expect(fakes.made.count == 1)
            #expect(await fakes.made[0].maxConcurrent == 1)
            #expect(engine.backupStatus.lastSuccess == at(2_000_000))
        }
    }

    @Test func aTickIsDroppedButAManualBackupQueuesBehindARunningAcceptBackup() async throws {
        try await withEngine { h in
            let clock = ClockBox(1_000_000)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let fakes = FakeCoordinators()
            let gate = OpenGate()
            fakes.gate = gate
            let ticker = FakeTicker()
            try engine.updateSettings { $0.backupFolder = folder }
            engine.startBackups(ticker: ticker, makeCoordinator: fakes.make)
            try await acceptNext(engine, h, sequence: 1)
            clock.advance(by: 301_000_000)
            ticker.fire()
            try engine.backUpNow()
            await gate.open()
            await engine.waitForBackups()
            #expect(await fakes.calls().map(\.now) == [at(1_000_000), at(302_000_000)])
            #expect(await fakes.made[0].maxConcurrent == 1)
        }
    }

    @Test func aBackupWaitsForAnotherProcessHoldingTheDestinationThenWritesItsSnapshot() async throws {
        try await withEngine { h in
            let clock = ClockBox(1_000_000)
            let engine = try RaceEngine(store: h.store, clock: { clock.now })
            let destination = h.scratch.appendingPathComponent("shared", isDirectory: true)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            let descriptor = open(
                destination.appendingPathComponent(".derby-backup.lock").path,
                O_CREAT | O_RDWR, 0o600)
            #expect(descriptor >= 0)
            #expect(flock(descriptor, LOCK_EX) == 0)
            try engine.updateSettings { $0.backupFolder = destination.path }
            engine.startBackups(ticker: FakeTicker())
            try await acceptNext(engine, h, sequence: 1)
            #expect(engine.backupStatus.isRunning)
            clock.advance(by: 1_000_000)
            try await acceptNext(engine, h, sequence: 2)
            #expect(try BackupDestination(folder: destination).snapshots().isEmpty)
            flock(descriptor, LOCK_UN)
            close(descriptor)
            await engine.waitForBackups()
            #expect(try BackupDestination(folder: destination).snapshots().count == 2)
            #expect(engine.backupStatus.failure == nil)
        }
    }

    @Test func theRealCoordinatorWritesASnapshotThatOpensAsAnEvent() async throws {
        try await withEngine { h in
            let destination = h.scratch.appendingPathComponent("backups", isDirectory: true)
            try configure(h, folder: destination.path)
            h.engine.startBackups(ticker: FakeTicker())
            try await acceptNext(h, sequence: 1)
            await h.engine.waitForBackups()
            let snapshot = try #require(try BackupDestination(folder: destination).snapshots().last)
            let copy = try EventStore.open(backup: snapshot)
            defer { try? copy.close() }
            #expect(try copy.loadRunRecords().filter { $0.acceptedAt != nil }.count == 4)
            #expect(h.engine.backupStatus.failure == nil)
        }
    }

    @Test func aReadOnlyDestinationIsAFailureNotACrash() async throws {
        try await withEngine { h in
            let destination = h.scratch.appendingPathComponent("locked", isDirectory: true)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: destination.path)
            defer {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o700], ofItemAtPath: destination.path)
            }
            try configure(h, folder: destination.path)
            h.engine.startBackups(ticker: FakeTicker())
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            await h.engine.waitForBackups()
            #expect(h.engine.backupStatus.failure != nil)
            #expect(h.engine.backupStatus.lastSuccess == nil)
            #expect(try h.status(heat) == .done)
        }
    }
}

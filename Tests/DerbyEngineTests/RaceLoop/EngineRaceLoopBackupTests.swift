import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

private actor BackupLog {
    private(set) var times: [Timestamp] = []
    private(set) var ranOnMainThread: [Bool] = []

    func record(_ at: Timestamp, mainThread: Bool) {
        times.append(at)
        ranOnMainThread.append(mainThread)
    }
}

private struct BackupBroke: Error {}

@MainActor
@Suite("EngineRaceLoopBackup")
struct EngineRaceLoopBackupTests {
    @Test func acceptingAHeatTriggersOneBackupStampedWithTheAcceptTime() async throws {
        try await withEngine(now: at(6_000)) { h in
            let log = BackupLog()
            h.engine.backupAction = { at in await log.record(at, mainThread: (pthread_main_np() != 0)) }
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            await h.engine.waitForBackups()
            #expect(await log.times == [at(6_000)])
        }
    }

    @Test func acceptingAPendingResultTriggersABackupToo() async throws {
        try await withEngine { h in
            let log = BackupLog()
            h.engine.backupAction = { at in await log.record(at, mainThread: false) }
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            try h.engine.acceptPending(heat: heat.id)
            await h.engine.waitForBackups()
            #expect(await log.times.count == 1)
        }
    }

    @Test func nothingButAcceptanceTriggersABackup() async throws {
        try await withEngine { h in
            let log = BackupLog()
            h.engine.backupAction = { at in await log.record(at, mainThread: false) }
            let heat = try h.raceHeat(.queued, sequence: 1)
            try await h.engine.stageHeat(heat.id)
            try h.seedPending(heat, standardTimes)
            try h.engine.discardPending(heat: heat.id)
            try h.engine.unstage(heat: heat.id)
            let busy = try h.raceHeat(.running, sequence: 2)
            try h.engine.abort(heat: busy.id)
            #expect(throws: EngineError.self) { try h.engine.accept(heat: heat.id, typed: []) }
            await h.engine.waitForBackups()
            #expect(await log.times.isEmpty)
        }
    }

    @Test func theBackupRunsOffTheMainThreadAndNeverHoldsUpTheCommand() async throws {
        try await withEngine { h in
            let log = BackupLog()
            let release = Latch()
            h.engine.backupAction = { at in
                await release.wait()
                await log.record(at, mainThread: (pthread_main_np() != 0))
            }
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            #expect(try h.status(heat) == .done)
            #expect(await log.times.isEmpty)
            release.open()
            await h.engine.waitForBackups()
            #expect(await log.ranOnMainThread == [false])
        }
    }

    @Test func aFailedBackupIsReportedAndTheAcceptanceStands() async throws {
        try await withEngine { h in
            h.engine.backupAction = { _ in throw BackupBroke() }
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            await h.engine.waitForBackups()
            #expect(h.engine.backupFailure != nil)
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func aLaterSuccessfulBackupClearsTheFailure() async throws {
        try await withEngine { h in
            let failing = BackupLog()
            h.engine.backupAction = { _ in throw BackupBroke() }
            let first = try h.raceHeat(.staged, sequence: 1)
            let second = try h.raceHeat(sequence: 2)
            try h.engine.accept(heat: first.id, typed: fourTyped)
            await h.engine.waitForBackups()
            h.engine.backupAction = { at in await failing.record(at, mainThread: false) }
            try await h.engine.stageHeat(second.id)
            try h.engine.accept(heat: second.id, typed: fourTyped)
            await h.engine.waitForBackups()
            #expect(h.engine.backupFailure == nil)
        }
    }

    @Test func theCoordinatorWritesASnapshotThatOpensAsAnEventWithTheAcceptedRuns() async throws {
        try await withEngine { h in
            let destination = BackupDestination(
                folder: h.scratch.appendingPathComponent("backups", isDirectory: true))
            h.engine.backUpOnAcceptance(
                BackupCoordinator(store: h.store, destination: destination))
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            await h.engine.waitForBackups()
            let snapshot = try #require(try destination.snapshots().last)
            let copy = try EventStore.open(backup: snapshot)
            defer { try? copy.close() }
            #expect(try copy.loadRunRecords().filter { $0.acceptedAt != nil }.count == 4)
            #expect(h.engine.backupFailure == nil)
        }
    }
}

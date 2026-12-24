import DerbyCore
import Foundation
import Testing

@testable import DerbyEngine

private struct Refused: Error {}

@MainActor
private final class BackupGate {
    let started = [Latch(), Latch(), Latch()]
    let release = [Latch(), Latch(), Latch()]
    var failing: Set<Int> = []
    private var entered = 0

    func enter() -> Int {
        defer { entered += 1 }
        started[entered].open()
        return entered
    }

    func shouldFail(_ call: Int) -> Bool { failing.contains(call) }
}

@MainActor
@Suite("EngineRaceLoopBackupOrder")
struct EngineRaceLoopBackupOrderTests {
    private func acceptNext(_ h: EngineHarness, sequence: Int) async throws {
        let heat = try h.raceHeat(sequence: sequence)
        try await h.engine.stageHeat(heat.id)
        try h.engine.accept(heat: heat.id, typed: fourTyped)
    }

    private func install(_ h: EngineHarness, _ gate: BackupGate) {
        h.engine.backupAction = { _ in
            let call = await gate.enter()
            await gate.release[call].wait()
            if await gate.shouldFail(call) { throw Refused() }
        }
    }

    @Test func anOlderBackupFinishingLastCannotOverwriteTheNewestFailure() async throws {
        try await withEngine { h in
            let gate = BackupGate()
            gate.failing = [1]
            install(h, gate)
            try await acceptNext(h, sequence: 1)
            await gate.started[0].wait()
            try await acceptNext(h, sequence: 2)
            await gate.started[1].wait()
            gate.release[1].open()
            await h.engine.outstandingBackups[2]?.value
            #expect(h.engine.backupFailure != nil)
            gate.release[0].open()
            await h.engine.waitForBackups()
            #expect(h.engine.backupFailure != nil)
        }
    }

    @Test func anOlderFailureFinishingLastCannotOverwriteTheNewestSuccess() async throws {
        try await withEngine { h in
            let gate = BackupGate()
            gate.failing = [0]
            install(h, gate)
            try await acceptNext(h, sequence: 1)
            await gate.started[0].wait()
            try await acceptNext(h, sequence: 2)
            await gate.started[1].wait()
            gate.release[1].open()
            await h.engine.outstandingBackups[2]?.value
            gate.release[0].open()
            await h.engine.waitForBackups()
            #expect(h.engine.backupFailure == nil)
        }
    }

    @Test func inOrderCompletionsEndWithTheNewestOutcome() async throws {
        try await withEngine { h in
            let gate = BackupGate()
            gate.failing = [0]
            install(h, gate)
            try await acceptNext(h, sequence: 1)
            await gate.started[0].wait()
            try await acceptNext(h, sequence: 2)
            await gate.started[1].wait()
            gate.release[0].open()
            await h.engine.outstandingBackups[1]?.value
            #expect(h.engine.backupFailure != nil)
            gate.release[1].open()
            await h.engine.waitForBackups()
            #expect(h.engine.backupFailure == nil)
        }
    }

    @Test func finishedBackupsLeaveTheOutstandingCollectionByThemselves() async throws {
        try await withEngine { h in
            let gate = BackupGate()
            install(h, gate)
            try await acceptNext(h, sequence: 1)
            await gate.started[0].wait()
            #expect(h.engine.outstandingBackups.count == 1)
            let task = try #require(h.engine.outstandingBackups.values.first)
            gate.release[0].open()
            await task.value
            #expect(h.engine.outstandingBackups.isEmpty)
        }
    }
}

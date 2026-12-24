import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation

@testable import DerbyApp

@MainActor
final class ManualTicker: BackupTicker {
    private(set) var isRunning = false
    private var tick: (@MainActor () -> Void)?

    func start(every microseconds: Int64, _ tick: @escaping @MainActor () -> Void) {
        isRunning = true
        self.tick = tick
    }

    func stop() {
        isRunning = false
        tick = nil
    }

    func fire() { tick?() }
}

actor RecordingBackups: BackupTriggering {
    private(set) var calls: [Timestamp] = []
    private(set) var finished = 0
    private var gate: Gate?

    init(holding gate: Gate? = nil) { self.gate = gate }

    func trigger(_ trigger: BackupTrigger, now: Timestamp) async throws -> BackupReport? {
        calls.append(now)
        if let gate { await gate.wait() }
        finished += 1
        let destination = BackupDestination(folder: URL(fileURLWithPath: "/Volumes/Backup"))
        return BackupReport(
            snapshot: BackupSnapshot(timestamp: now, folder: destination.folder, destination: destination),
            pruned: [])
    }
}

actor Gate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        opened = true
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume() }
    }
}

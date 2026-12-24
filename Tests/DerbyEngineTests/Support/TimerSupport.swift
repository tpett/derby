import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation
import GRDB

@testable import DerbyEngine

enum TimerCall: Equatable, Sendable {
    case connect, disconnect, reset
    case arm(Set<Int>)
    case forceEnd
}

struct TimerRefused: Error {}

actor RecordingTimer: TimerAdapter {
    nonisolated let events: AsyncStream<TimerEvent>
    nonisolated let supportsForceEnd: Bool
    let sim: SimulatorTimer
    private(set) var calls: [TimerCall] = []
    private var connectFailures: Int

    init(sim: SimulatorTimer, connectFailures: Int = 0) {
        self.sim = sim
        events = sim.events
        supportsForceEnd = sim.supportsForceEnd
        self.connectFailures = connectFailures
    }

    func connect() async throws {
        calls.append(.connect)
        if connectFailures > 0 {
            connectFailures -= 1
            throw TimerRefused()
        }
        try await sim.connect()
    }

    func disconnect() async {
        calls.append(.disconnect)
        await sim.disconnect()
    }

    func reset() async throws {
        calls.append(.reset)
        try await sim.reset()
    }

    func arm(lanes: Set<Int>) async throws {
        calls.append(.arm(lanes))
        try await sim.arm(lanes: lanes)
    }

    func forceEnd() async throws {
        calls.append(.forceEnd)
        try await sim.forceEnd()
    }

    func clearCalls() { calls = [] }

    func failNextConnects(_ count: Int) { connectFailures = count }
}

@MainActor
final class ManualScheduler: TimerScheduler {
    private struct Entry {
        let id: Int
        let due: Int
        let action: @MainActor () async -> Void
    }

    private var now = 0
    private var nextID = 0
    private var entries: [Entry] = []
    private(set) var cancelCount = 0

    /// Seconds until each scheduled task is due, soonest first.
    var pendingDelays: [Int] { entries.map { $0.due - now }.sorted() }

    func schedule(
        afterSeconds seconds: Int, _ action: @escaping @MainActor () async -> Void
    ) -> TimerScheduledTask {
        nextID += 1
        let id = nextID
        entries.append(Entry(id: id, due: now + seconds, action: action))
        return TimerScheduledTask { [weak self] in
            self?.cancelCount += 1
            self?.entries.removeAll { $0.id == id }
        }
    }

    func advance(seconds: Int) async {
        let target = now + seconds
        while let next = entries.filter({ $0.due <= target }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            entries.removeAll { $0.id == next.id }
            now = max(now, next.due)
            await next.action()
        }
        now = target
    }
}

extension EngineHarness {
    /// Entries for lanes `1...laneCount` unless `lanes` names the occupied ones.
    @discardableResult
    func addHeat(
        status: HeatStatus, lanes: [Int] = [1, 2, 3, 4], stage: HeatStage = .main
    ) throws -> (heat: Int64, entries: [Int: Int64]) {
        var entries: [Int: Int64] = [:]
        for lane in lanes { entries[lane] = try addEntry(number: 100 + lane) }
        let cars = entries
        let heat = try store.perform("seed-heat", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: stage, groupKey: "all", sequence: 1, kind: .scheduled, counts: true,
                status: status, scheduleID: nil)
            let id = try tx.insert(&heat)
            for (lane, entry) in cars {
                var row = HeatLaneRecord(heatID: id, lane: lane, entryID: entry)
                try tx.insert(&row)
            }
            return id
        }
        return (heat, entries)
    }

    func addRun(entryID: Int64, heat: Int64, attempt: Int, accepted: Bool, lane: Int = 1) throws {
        try store.perform("seed-run", at: at(1)) { tx in
            var run = RunRecord(
                heatID: heat, attempt: attempt, lane: lane, entryID: entryID, timeUs: 3_000_000,
                outcome: .finished, source: .manual, acceptedAt: accepted ? at(3) : nil)
            try tx.insert(&run)
        }
    }

    func heatStatus(_ id: Int64) throws -> HeatStatus {
        try store.database.read { try HeatRecord.fetchOne($0, key: id)!.status }
    }

    func setHeatStatus(_ id: Int64, _ status: HeatStatus) throws {
        try store.database.write { db in
            var heat = try HeatRecord.fetchOne(db, key: id)!
            heat.status = status
            try heat.update(db)
        }
    }

    func runs(heat: Int64) throws -> [RunRecord] {
        try store.database.read {
            try RunRecord.filter(Column("heat_id") == heat).order(Column("attempt"), Column("lane"))
                .fetchAll($0)
        }
    }

    func timerLogRows() throws -> [TimerLogRecord] {
        try store.database.read { try TimerLogRecord.order(Column("id")).fetchAll($0) }
    }

    func rowCount(_ table: String) throws -> Int {
        try store.database.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")! }
    }

    func storedTimerSettings() throws -> String? { try settingsRecord().timerSettings }
}

@MainActor
struct TimerRig {
    let h: EngineHarness
    let sim: SimulatorTimer
    let adapter: RecordingTimer
    let scheduler: ManualScheduler

    var engine: RaceEngine { h.engine }
    var warnings: [TimerWarning] { engine.timerState.notices.map(\.warning) }

    func settle() async {
        await engine.drainTimerEvents()
    }
}

@MainActor
@discardableResult
func withTimerRig<T>(
    laneCount: Int = 4, faults: Set<SimulatorFault> = [], supportsForceEnd: Bool = true,
    connectFailures: Int = 0, attach: Bool = true,
    _ body: (TimerRig) async throws -> T
) async throws -> T {
    try await withEngine { h in
        if laneCount != 4 { try h.engine.updateSettings { $0.laneCount = laneCount } }
        let sim = SimulatorTimer(
            configuration: .init(seed: 11, faults: faults, supportsForceEnd: supportsForceEnd))
        let adapter = RecordingTimer(sim: sim, connectFailures: connectFailures)
        let scheduler = ManualScheduler()
        let rig = TimerRig(h: h, sim: sim, adapter: adapter, scheduler: scheduler)
        if attach { try await h.engine.attachTimer(adapter, scheduler: scheduler) }
        do {
            let result = try await body(rig)
            await sim.finishEvents()
            return result
        } catch {
            await sim.finishEvents()
            throw error
        }
    }
}

func laneResults(_ times: [Int: Int?]) -> [DerbyTimer.LaneResult] {
    times.keys.sorted().map { DerbyTimer.LaneResult(lane: $0, time: times[$0]!, place: nil) }
}

@MainActor
final class Latch {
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

final class TerminationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var isSet: Bool { lock.withLock { value } }

    func set() {
        let pending = lock.withLock {
            value = true
            defer { waiters = [] }
            return waiters
        }
        for waiter in pending { waiter.resume() }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let done = lock.withLock {
                if !value { waiters.append(continuation) }
                return value
            }
            if done { continuation.resume() }
        }
    }
}

/// An adapter on the main actor whose calls never hop, so a test decides when each one suspends.
@MainActor
final class ControlledTimer: TimerAdapter {
    nonisolated let events: AsyncStream<TimerEvent>
    nonisolated let supportsForceEnd = true
    private let continuation: AsyncStream<TimerEvent>.Continuation
    private let termination = TerminationFlag()
    private(set) var calls: [TimerCall] = [] {
        didSet { resumeCallWaiters() }
    }
    private var callWaiters: [(call: TimerCall, count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    var resetHook: (@MainActor () -> Void)?
    var connectLatch: Latch?
    var resetLatch: Latch?
    var connectError: (any Error)?
    var armError: (any Error)?

    var eventsTerminated: Bool { termination.isSet }

    init() {
        let (stream, continuation) = AsyncStream<TimerEvent>.makeStream()
        events = stream
        self.continuation = continuation
        let flag = termination
        continuation.onTermination = { _ in flag.set() }
    }

    func waitForCall(_ call: TimerCall, count: Int = 1) async {
        if calls.filter({ $0 == call }).count >= count { return }
        await withCheckedContinuation { callWaiters.append((call, count, $0)) }
    }

    func waitForTermination() async { await termination.wait() }

    private func resumeCallWaiters() {
        let ready = callWaiters.filter { w in calls.filter { $0 == w.call }.count >= w.count }
        callWaiters.removeAll { w in calls.filter { $0 == w.call }.count >= w.count }
        for waiter in ready { waiter.continuation.resume() }
    }

    func emit(_ event: TimerEvent) { continuation.yield(event) }
    func finish() { continuation.finish() }

    func connect() async throws {
        calls.append(.connect)
        if let latch = connectLatch {
            connectLatch = nil
            await latch.wait()
        }
        if let error = connectError {
            connectError = nil
            throw error
        }
    }

    func disconnect() async { calls.append(.disconnect) }

    func reset() async throws {
        calls.append(.reset)
        resetHook?()
        if let latch = resetLatch {
            resetLatch = nil
            await latch.wait()
        }
    }

    func arm(lanes: Set<Int>) async throws {
        calls.append(.arm(lanes))
        if let error = armError { throw error }
    }

    func forceEnd() async throws { calls.append(.forceEnd) }
}

@MainActor
struct ControlledRig {
    let h: EngineHarness
    let timer: ControlledTimer
    let scheduler: ManualScheduler

    var engine: RaceEngine { h.engine }
    var warnings: [TimerWarning] { engine.timerState.notices.map(\.warning) }

    func emitAndWait(_ event: TimerEvent) async {
        let target = engine.handledTimerEvents + 1
        timer.emit(event)
        await engine.waitForTimerEvents(handled: target)
    }
}

@MainActor
@discardableResult
func withControlledRig<T>(
    attach: Bool = true, _ body: (ControlledRig) async throws -> T
) async throws -> T {
    try await withEngine { h in
        let rig = ControlledRig(h: h, timer: ControlledTimer(), scheduler: ManualScheduler())
        if attach { try await h.engine.attachTimer(rig.timer, scheduler: rig.scheduler) }
        return try await body(rig)
    }
}

extension EngineHarness {
    func retire(_ entry: Int64, removed: Bool) throws {
        try store.database.write { db in
            var record = try EntryRecord.fetchOne(db, key: entry)!
            if removed { record.removedAt = at(2) } else { record.withdrawnAt = at(2) }
            try record.update(db)
        }
    }

    func storeTimerSettings(_ json: String) throws {
        try store.database.write { db in
            var record = try SettingsRecord.fetchOne(db)!
            record.timerSettings = json
            try record.update(db)
        }
    }
}

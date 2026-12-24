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

    /// Seconds until each scheduled task is due, soonest first.
    var pendingDelays: [Int] { entries.map { $0.due - now }.sorted() }

    func schedule(
        afterSeconds seconds: Int, _ action: @escaping @MainActor () async -> Void
    ) -> TimerScheduledTask {
        nextID += 1
        let id = nextID
        entries.append(Entry(id: id, due: now + seconds, action: action))
        return TimerScheduledTask { [weak self] in self?.entries.removeAll { $0.id == id } }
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

    /// Ends the simulator's stream and waits until the engine has handled every event in it.
    func settle() async {
        await sim.finishEvents()
        await engine.timerPumpFinished()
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

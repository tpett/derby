import DerbyCore
import DerbyEngine
import DerbyStore
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
extension SettingsFixture {
    func raceModel(cars: Int = 4, laneCount: Int = 4) throws -> RaceControlModel {
        try engine.updateSettings { $0.laneCount = laneCount }
        try readyCars(cars)
        try engine.buildSchedule(seed: 1)
        return RaceControlModel(engine: engine)
    }

    var heats: [ScheduledHeat] {
        engine.snapshot.schedule.heats.sorted { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
    }

    func heat(_ id: Int) -> ScheduledHeat? { engine.snapshot.schedule.heats.first { $0.id == id } }

    @discardableResult
    func attachTimer(
        _ stub: StubTimer = StubTimer(), scheduler: ManualScheduler = ManualScheduler()
    ) async throws -> StubTimer {
        try await engine.attachTimer(stub, scheduler: scheduler)
        return stub
    }

    func seedPending(heat id: Int, times: [Int: Int?]) throws {
        let lanes = try XCTUnwrap(heat(id)).lanes
        try store.perform("seed-pending", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            for lane in times.keys.sorted() {
                var run = RunRecord(
                    heatID: Int64(id), attempt: 1, lane: lane,
                    entryID: lanes[lane - 1]!.rawValue, timeUs: times[lane]!,
                    outcome: .finished, source: .timer, acceptedAt: nil)
                try tx.insert(&run)
            }
        }
        try engine.reload()
    }

    func runs(heat id: Int) -> [RunSnapshot] { engine.snapshot.runs.filter { $0.heatID == id } }
}

@MainActor
extension RaceControlModel {
    func type(_ times: [String]) {
        for (index, time) in times.enumerated() { setTime(lane: index + 1, time) }
    }

    func stageAndAccept(_ times: [String] = ["3.1", "3.2", "3.3", "3.4"]) async {
        await stageNext()
        type(times)
        accept()
    }
}

actor ArmFailingTimer: TimerAdapter {
    nonisolated let events: AsyncStream<TimerEvent>
    nonisolated let supportsForceEnd = false

    init() { (events, _) = AsyncStream.makeStream() }

    func connect() async throws {}
    func disconnect() async {}
    func reset() async throws {}
    func arm(lanes: Set<Int>) async throws { throw StubTimerFailure() }
    func forceEnd() async throws {}
}

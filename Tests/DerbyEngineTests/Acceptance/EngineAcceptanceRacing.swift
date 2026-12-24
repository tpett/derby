import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

struct PresentCar: Equatable {
    var lane: Int
    var entry: EntryID
}

struct RaceableHeatMissing: Error {}

func seconds(_ micros: Int) -> String {
    let fraction = String(micros % 1_000_000)
    return "\(micros / 1_000_000)." + String(repeating: "0", count: 6 - fraction.count) + fraction
}

extension AcceptanceEvent {
    var heats: [ScheduledHeat] { engine.snapshot.schedule.heats }

    func heat(_ id: Int) throws -> ScheduledHeat {
        try #require(heats.first { $0.id == id })
    }

    func status(_ id: Int) throws -> HeatStatus { try heat(id).status }

    func nextQueued() -> ScheduledHeat? {
        heats.filter { $0.status == .queued }.min { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
    }

    /// Cars that can race: withdrawn and removed cars keep their lane but have no time.
    func present(_ heat: ScheduledHeat) -> [PresentCar] {
        let active = Set(
            engine.snapshot.roster.filter { !$0.isWithdrawn && !$0.isRemoved }.map(\.id))
        return heat.lanes.enumerated().compactMap { index, car in
            guard let car, active.contains(car) else { return nil }
            return PresentCar(lane: index + 1, entry: car)
        }
    }

    func carsOf(_ id: Int) throws -> [EntryID] { try present(heat(id)).map(\.entry) }

    func timeFor(heat: Int, _ car: PresentCar) -> Int {
        2_800_000 + ((Int(car.entry.rawValue) * 131 + car.lane * 17 + heat * 29) % 997) * 400
    }

    func typedResults(
        for id: Int, outcomes: [Int: LaneOutcome] = [:], equal: Bool = false
    ) throws -> [TypedLaneResult] {
        try present(heat(id)).map { car in
            let outcome = outcomes[car.lane] ?? .finished
            let time = outcome == .finished ? seconds(equal ? 3_000_000 : timeFor(heat: id, car)) : ""
            return TypedLaneResult(lane: car.lane, time: time, outcome: outcome)
        }
    }

    /// Runs one heat the way this mode races: through the timer simulator and the pending result, or
    /// by typing the times. Lanes in `outcomes` are jumped or disabled; `equal` makes every time 3 s.
    func race(
        _ id: Int, outcomes: [Int: LaneOutcome] = [:], equal: Bool = false
    ) async throws {
        if try status(id) == .queued { try await engine.stageHeat(id) }
        switch config.mode {
        case .typed:
            try engine.accept(
                heat: id, typed: try typedResults(for: id, outcomes: outcomes, equal: equal))
        case .simulator:
            let timer = try #require(sim)
            if try status(id) == .staged { try await engine.arm(heat: id) }
            try await timer.runHeat()
            await engine.drainTimerEvents()
            try engine.acceptPending(heat: id)
            for (lane, outcome) in outcomes {
                try engine.editRun(heat: id, lane: lane, time: "", outcome: outcome)
            }
            if equal {
                for car in try present(heat(id)) where outcomes[car.lane] == nil {
                    try engine.editRun(heat: id, lane: car.lane, time: "3", outcome: .finished)
                }
            }
        }
        #expect(try status(id) == .done)
    }

    /// The next queued heat with a car that can race; heats whose cars are all gone are skipped.
    func nextRaceable() throws -> ScheduledHeat {
        while let next = nextQueued() {
            if !present(next).isEmpty { return next }
            try engine.skipHeat(next.id)
        }
        throw RaceableHeatMissing()
    }

    @discardableResult
    func raceNextHeat(outcomes: [Int: LaneOutcome] = [:]) async throws -> Int {
        let next = try nextRaceable()
        try await race(next.id, outcomes: outcomes)
        return next.id
    }

    /// Races, voids or skips heats until none is queued.
    func raceRemaining() async throws {
        while let next = nextQueued() {
            if present(next).isEmpty {
                try engine.skipHeat(next.id)
            } else {
                try await race(next.id)
            }
        }
    }

    /// Stages the heat and leaves a saved result on it, as a heat in the middle of racing.
    func leaveResultPending(_ id: Int) async throws {
        try await engine.stageHeat(id)
        switch config.mode {
        case .typed:
            try engine.saveTypedResult(heat: id, typed: try typedResults(for: id))
        case .simulator:
            let timer = try #require(sim)
            try await engine.arm(heat: id)
            try await timer.runHeat()
            await engine.drainTimerEvents()
        }
    }

    func pendingRuns(_ id: Int) throws -> [RunRecord] {
        try h.runs(heat: Int64(id)).filter { $0.acceptedAt == nil }
    }

    func acceptedRuns(_ id: Int) throws -> [RunRecord] {
        try h.runs(heat: Int64(id)).filter { $0.acceptedAt != nil }
    }
}

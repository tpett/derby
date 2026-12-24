import DerbyCore

/// What the operator typed for one lane: the time as text, or an outcome that has no time.
public struct TypedLaneResult: Sendable, Equatable {
    public var lane: Int
    public var time: String
    public var outcome: LaneOutcome

    public init(lane: Int, time: String = "", outcome: LaneOutcome = .finished) {
        self.lane = lane
        self.time = time
        self.outcome = outcome
    }
}

enum TypedResultValidator {
    /// `occupied` maps each lane holding a present car to its entry. Rows come back in lane order,
    /// one per occupied lane.
    static func validate(
        _ typed: [TypedLaneResult], occupied: [Int: Int64], laneCount: Int
    ) throws -> [LaneResult] {
        let lastLane = max(laneCount, occupied.keys.max() ?? 0)
        var byLane: [Int: TypedLaneResult] = [:]
        for entry in typed.sorted(by: { $0.lane < $1.lane }) {
            guard (1...lastLane).contains(entry.lane) else {
                throw EngineError.invalidLaneResult(lane: entry.lane, .unknownLane)
            }
            guard byLane.updateValue(entry, forKey: entry.lane) == nil else {
                throw EngineError.invalidLaneResult(lane: entry.lane, .duplicateLane)
            }
        }
        var results: [LaneResult] = []
        for lane in 1...lastLane {
            let entry = byLane[lane]
            let blank = entry.map { $0.time.allSatisfy(\.isWhitespace) } ?? true
            guard occupied[lane] != nil else {
                if let entry, !blank || entry.outcome != .finished {
                    throw EngineError.invalidLaneResult(lane: lane, .noCarInLane)
                }
                continue
            }
            guard let entry else { throw EngineError.invalidLaneResult(lane: lane, .missingTime) }
            if entry.outcome == .finished {
                guard !blank else { throw EngineError.invalidLaneResult(lane: lane, .missingTime) }
                guard let time = RaceTime(parsing: entry.time) else {
                    throw EngineError.invalidLaneResult(lane: lane, .invalidTime)
                }
                results.append(LaneResult(lane: lane, timeUs: time.microseconds, outcome: .finished))
            } else {
                guard blank else {
                    throw EngineError.invalidLaneResult(lane: lane, .timeWithUnfinishedOutcome)
                }
                results.append(LaneResult(lane: lane, timeUs: nil, outcome: entry.outcome))
            }
        }
        guard !results.isEmpty else { throw EngineError.emptyHeat }
        return results
    }
}

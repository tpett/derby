/// An average in units of 100 µs: seconds to four decimals.
public struct Average: Sendable, Hashable, Comparable {
    public var hundredMicros: Int

    public init(hundredMicros: Int) {
        self.hundredMicros = hundredMicros
    }

    public static func < (a: Self, b: Self) -> Bool { a.hundredMicros < b.hundredMicros }

    /// Exact mean of `times`, rounded half up. `nil` when `times` is empty.
    init?(roundingMeanOf times: [Int]) {
        guard !times.isEmpty else { return nil }
        let divisor = times.count * 100
        var quotient = 0
        var remainder = 0
        for time in times {
            let (q, r) = time.quotientAndRemainder(dividingBy: divisor)
            quotient += q
            remainder += r
        }
        let (extra, rest) = remainder.quotientAndRemainder(dividingBy: divisor)
        quotient += extra
        if rest >= divisor - rest { quotient += 1 }
        self.init(hundredMicros: quotient)
    }
}

public struct CarScore: Sendable, Hashable {
    public enum State: Sendable, Hashable {
        /// Every lane has a counting run and at most the dropped run is unfinished.
        case complete(Average)
        /// Every lane has a counting run but too many are unfinished. The average is of
        /// the finished runs with nothing dropped.
        case incomplete(finished: Int, average: Average?)
        /// A lane has no counting run yet. The average is of the finished runs so far.
        case provisional(finished: Int, average: Average?)
    }

    public var entry: EntryID
    public var state: State
}

public enum Scoring {
    public static func countingRuns(
        runs: [Run], heats: [Heat], stage: HeatStage = .main
    ) -> [CountingKey: Run] {
        var eligible: [Int: Heat] = [:]
        for heat in heats where heat.counts && heat.status != .voided && heat.stage == stage {
            eligible[heat.id] = heat
        }
        var chosen: [CountingKey: Run] = [:]
        for run in runs {
            guard run.acceptedAt != nil, eligible[run.heatID] != nil else { continue }
            let key = CountingKey(entry: run.entryID, stage: stage, lane: run.lane)
            if let current = chosen[key], !isLater(run, than: current) { continue }
            chosen[key] = run
        }
        return chosen
    }

    public static func score(
        entry: EntryID, runs: [Run], heats: [Heat], stage: HeatStage = .main,
        laneCount: Int, dropSlowest: Bool
    ) -> CarScore {
        let counting = countingRuns(
            runs: runs.filter { $0.entryID == entry }, heats: heats, stage: stage)
        let laneRuns = (1...max(laneCount, 1)).compactMap {
            counting[CountingKey(entry: entry, stage: stage, lane: $0)]
        }
        let finishedTimes = laneRuns.compactMap(\.finishedTimeUs)
        let finished = finishedTimes.count
        let state: CarScore.State

        if laneRuns.count < laneCount {
            state = .provisional(
                finished: finished, average: Average(roundingMeanOf: finishedTimes))
        } else {
            let unfinished = laneRuns.count - finished
            var kept = finishedTimes
            var remainingUnfinished = unfinished
            if dropSlowest && laneRuns.count > 1 {
                if unfinished > 0 {
                    remainingUnfinished -= 1
                } else if let slowest = kept.indices.max(by: { kept[$0] < kept[$1] }) {
                    kept.remove(at: slowest)
                }
            }
            if remainingUnfinished > 0 {
                state = .incomplete(
                    finished: finished, average: Average(roundingMeanOf: finishedTimes))
            } else if let average = Average(roundingMeanOf: kept) {
                state = .complete(average)
            } else {
                state = .incomplete(finished: finished, average: nil)
            }
        }
        return CarScore(entry: entry, state: state)
    }

    /// Finished lanes by time; equal times share a place and the next place is skipped.
    public static func places(in lanes: [LaneResult]) -> [Int: Int] {
        let finished = lanes.compactMap { lane -> (lane: Int, time: Int)? in
            guard lane.outcome == .finished, let time = lane.timeUs, time >= 0 else { return nil }
            return (lane.lane, time)
        }
        var places: [Int: Int] = [:]
        for result in finished {
            places[result.lane] = 1 + finished.filter { $0.time < result.time }.count
        }
        return places
    }

    public static func fastestSingleRun(in countingRuns: [Run]) -> Run? {
        countingRuns.filter { $0.finishedTimeUs != nil }
            .min { $0.finishedTimeUs! < $1.finishedTimeUs! }
    }

    /// Counts every accepted run for the entry: counting, replaced, in any heat or stage.
    public static func jumpedRailCount(entry: EntryID, runs: [Run]) -> Int {
        runs.filter { $0.entryID == entry && $0.acceptedAt != nil && $0.outcome == .jumpedRail }
            .count
    }

    private static func isLater(_ a: Run, than b: Run) -> Bool {
        (a.acceptedAt!, a.attempt, a.heatID) > (b.acceptedAt!, b.attempt, b.heatID)
    }
}

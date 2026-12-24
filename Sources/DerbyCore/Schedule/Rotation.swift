/// A one-round lane-rotation schedule for a single group.
/// Cars are identified by their index `0..<carCount` in the caller's own ordering.
public struct RotationSchedule: Equatable, Sendable {
    public let carCount: Int
    public let laneCount: Int
    public let seed: UInt64
    public let offsets: [Int]
    /// `heats[h][lane]` is the car index in that lane, or nil for an empty lane.
    public let heats: [[Int?]]
    public let maxMeetings: Int
    public let backToBackRuns: Int

    public static func build(carCount: Int, laneCount: Int, seed: UInt64) -> RotationSchedule {
        precondition(carCount >= 1 && laneCount >= 1)
        let heatCount = max(carCount, laneCount)
        let choice = chooseOffsets(carCount: carCount, laneCount: laneCount)

        var order = Array(0..<carCount)
        var rng = SplitMix64(seed: seed)
        for i in stride(from: carCount - 1, to: 0, by: -1) {
            order.swapAt(i, Int(rng.next() % UInt64(i + 1)))
        }

        let heats: [[Int?]] = (0..<heatCount).map { h in
            choice.offsets.map { offset in
                let position = (h + offset) % heatCount
                return position < carCount ? order[position] : nil
            }
        }
        return RotationSchedule(
            carCount: carCount, laneCount: laneCount, seed: seed, offsets: choice.offsets,
            heats: heats, maxMeetings: choice.maxMeetings, backToBackRuns: choice.backToBack)
    }

    /// Searches every ascending offset set starting at 0 and keeps the first best by
    /// (most meetings, back-to-back runs). Both scores depend only on the pairwise offset
    /// differences: cars x<y meet in c[y-x] heats, where c counts ordered lane pairs by
    /// difference. Meeting counts are kept incrementally so partial sets already worse than
    /// the best are pruned.
    static func chooseOffsets(carCount n: Int, laneCount l: Int)
        -> (offsets: [Int], maxMeetings: Int, backToBack: Int)
    {
        var search = OffsetSearch(cars: n, lanes: l)
        if l > 1 { search.extend(1, mostSoFar: 0) }
        if l == 1 { return ([0], 0, n - 1) }
        return (search.bestOffsets, search.bestMeetings, search.bestBackToBack)
    }
}

private struct OffsetSearch {
    let n: Int
    let l: Int
    let m: Int
    var offsets: [Int]
    var counts: [Int]
    var bestOffsets: [Int] = []
    var bestMeetings = Int.max
    var bestBackToBack = Int.max

    init(cars: Int, lanes: Int) {
        n = cars
        l = lanes
        m = max(cars, lanes)
        offsets = [Int](repeating: 0, count: lanes)
        counts = [Int](repeating: 0, count: max(cars, lanes))
    }

    mutating func extend(_ index: Int, mostSoFar: Int) {
        if index == l {
            leaf(mostSoFar)
            return
        }
        let low = offsets[index - 1] + 1
        let high = m - (l - index)
        if low > high { return }
        for value in low...high {
            offsets[index] = value
            var most = mostSoFar
            var touched = 0
            for i in 0..<index {
                let forward = value - offsets[i]
                let backward = m - forward
                if forward < n {
                    counts[forward] += 1
                    most = max(most, counts[forward])
                }
                if backward < n {
                    counts[backward] += 1
                    most = max(most, counts[backward])
                }
                touched = i + 1
                if most > bestMeetings { break }
            }
            if most <= bestMeetings { extend(index + 1, mostSoFar: most) }
            for i in 0..<touched {
                let forward = value - offsets[i]
                let backward = m - forward
                if forward < n { counts[forward] -= 1 }
                if backward < n { counts[backward] -= 1 }
            }
        }
    }

    private mutating func leaf(_ meetings: Int) {
        var backToBack = 0
        for a in 0..<l {
            for b in 0..<l where a != b && (offsets[b] - offsets[a] + m) % m == 1 {
                // The car whose heat h would be the last heat has no next heat.
                backToBack += n - ((offsets[b] - 1 + m) % m < n ? 1 : 0)
            }
        }
        if meetings < bestMeetings || (meetings == bestMeetings && backToBack < bestBackToBack) {
            bestOffsets = offsets
            bestMeetings = meetings
            bestBackToBack = backToBack
        }
    }
}

struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

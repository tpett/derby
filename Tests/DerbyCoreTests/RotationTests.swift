import Testing

@testable import DerbyCore

private func measure(_ heats: [[Int?]]) -> (maxMeetings: Int, backToBack: Int) {
    var meetings: [[Int]: Int] = [:]
    var backToBack = 0
    for (h, heat) in heats.enumerated() {
        let cars = heat.compactMap { $0 }.sorted()
        for i in cars.indices {
            for j in cars.indices where j > i { meetings[[cars[i], cars[j]], default: 0] += 1 }
        }
        if h + 1 < heats.count {
            let next = Set(heats[h + 1].compactMap { $0 })
            backToBack += cars.filter(next.contains).count
        }
    }
    return (meetings.values.max() ?? 0, backToBack)
}

@Suite(.serialized) struct RotationTests {
    @Test(arguments: [
        (1, 4, [0, 1, 2, 3], 0, 3),
        (3, 4, [0, 1, 2, 3], 4, 9),
        (4, 4, [0, 1, 2, 3], 4, 12),
        (5, 5, [0, 1, 2, 3], 3, 12),
        (8, 8, [0, 1, 3, 5], 2, 7),
        (10, 10, [0, 2, 4, 7], 2, 0),
        (13, 13, [0, 1, 3, 9], 1, 12),
        (16, 16, [0, 2, 5, 12], 1, 0),
        (24, 24, [0, 2, 5, 9], 1, 0),
    ])
    func fourLaneTable(cars: Int, heats: Int, offsets: [Int], meetings: Int, backToBack: Int) {
        let s = RotationSchedule.build(carCount: cars, laneCount: 4, seed: 7)
        #expect(s.heats.count == heats)
        #expect(s.offsets == offsets)
        #expect(s.maxMeetings == meetings)
        #expect(s.backToBackRuns == backToBack)
        let m = measure(s.heats)
        #expect(m.maxMeetings == meetings)
        #expect(m.backToBack == backToBack)
    }

    @Test func everyCarRunsEveryLaneOnce() {
        for lanes in 2...4 {
            for n in 1...100 {
                let s = RotationSchedule.build(carCount: n, laneCount: lanes, seed: UInt64(n))
                #expect(s.heats.count == max(n, lanes))
                #expect(s.heats.allSatisfy { $0.count == lanes })
                for car in 0..<n {
                    for lane in 0..<lanes {
                        let runs = s.heats.filter { $0[lane] == car }.count
                        #expect(runs == 1, "n=\(n) lanes=\(lanes) car=\(car) lane=\(lane)")
                    }
                }
                let m = measure(s.heats)
                #expect(m.maxMeetings == s.maxMeetings)
                #expect(m.backToBack == s.backToBackRuns)
            }
        }
    }

    @Test func sameSeedSameLineupDifferentSeedShuffles() {
        let a = RotationSchedule.build(carCount: 20, laneCount: 4, seed: 42)
        let b = RotationSchedule.build(carCount: 20, laneCount: 4, seed: 42)
        let c = RotationSchedule.build(carCount: 20, laneCount: 4, seed: 43)
        #expect(a == b)
        #expect(a.seed == 42)
        #expect(a.heats != c.heats)
        #expect(a.offsets == c.offsets)
    }

    @Test(arguments: [
        (1, [0, 1], 0, 1),
        (2, [0, 1], 2, 2),
        (3, [0, 1], 1, 2),
    ])
    func twoLaneLowerEdge(cars: Int, offsets: [Int], meetings: Int, backToBack: Int) {
        let s = RotationSchedule.build(carCount: cars, laneCount: 2, seed: 3)
        let m = measure(s.heats)
        #expect(s.offsets == offsets)
        #expect(m.maxMeetings == s.maxMeetings)
        #expect(m.backToBack == s.backToBackRuns)
        #expect(s.maxMeetings == meetings)
        #expect(s.backToBackRuns == backToBack)
    }

    @Test func hundredCarsOnFourLanesIsFast() {
        let elapsed = ContinuousClock().measure {
            _ = RotationSchedule.build(carCount: 100, laneCount: 4, seed: 1)
        }
        #expect(elapsed < .seconds(1))
    }

    @Test func fullSweepIsFast() {
        let elapsed = ContinuousClock().measure {
            for lanes in 2...4 {
                for n in 1...100 { _ = RotationSchedule.build(carCount: n, laneCount: lanes, seed: 1) }
            }
        }
        #expect(elapsed < .seconds(20))
    }
}

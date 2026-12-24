import Testing

@testable import DerbyCore

struct StableShuffleTests {
    @Test func splitMixProducesItsPublishedSequence() {
        var one = SplitMix64(seed: 1)
        var zero = SplitMix64(seed: 0)
        #expect(one.next() == 10_451_216_379_200_822_465)
        #expect(zero.next() == 16_294_208_416_658_607_535)
    }

    @Test func shuffleMatchesAPinnedVector() {
        var generator = SplitMix64(seed: 42)
        #expect(StableShuffle.shuffled(Array(0..<10), using: &generator) == [0, 9, 5, 8, 6, 4, 7, 2, 1, 3])
    }

    @Test func boundedDrawsStayBelowTheBound() {
        var generator = SplitMix64(seed: 5)
        for bound in 1...50 { #expect(StableShuffle.below(UInt64(bound), using: &generator) < UInt64(bound)) }
    }

    @Test func rotationOrderFollowsThePinnedShuffleOfItsSeed() {
        let schedule = RotationSchedule.build(carCount: 10, laneCount: 4, seed: 42)
        let order = [0, 9, 5, 8, 6, 4, 7, 2, 1, 3]
        let expected: [[Int?]] = (0..<10).map { h in
            schedule.offsets.map { order[($0 + h) % 10] }
        }
        #expect(schedule.heats == expected)
    }
}

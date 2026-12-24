import DerbyTimer
import Testing

@testable import DerbyEngine

@Suite("EngineTimerResultMapper")
struct EngineTimerResultMapperTests {
    private let identity = TimerLaneMapping(laneCount: 4)
    private let all: [Int: Int64] = [1: 11, 2: 12, 3: 13, 4: 14]

    private func sensor(_ number: Int, _ time: Int?, place: Int? = nil) -> DerbyTimer.LaneResult {
        DerbyTimer.LaneResult(lane: number, time: time, place: place)
    }

    @Test func mapsEachSensorToItsTrackLane() throws {
        let mapping = try #require(identity.assigning(sensor: 2, toLane: 1))
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_100_000), sensor(2, 3_200_000), sensor(3, 3_300_000), sensor(4, 3_400_000)],
            mapping: mapping, cars: all)
        #expect(
            mapped.rows == [
                .init(lane: 1, entryID: 11, timeUs: 3_200_000),
                .init(lane: 2, entryID: 12, timeUs: 3_100_000),
                .init(lane: 3, entryID: 13, timeUs: 3_300_000),
                .init(lane: 4, entryID: 14, timeUs: 3_400_000),
            ])
        #expect(mapped.flags.isEmpty)
    }

    @Test func resultOrderDoesNotMatter() {
        let forward = [sensor(1, 3_000_000), sensor(2, 3_100_000), sensor(3, 3_200_000)]
        let a = TimerResultMapper.map(forward, mapping: identity, cars: all)
        let b = TimerResultMapper.map(forward.reversed(), mapping: identity, cars: all)
        #expect(a.rows == b.rows)
        #expect(a.flags == b.flags)
    }

    @Test func aCarLaneTheTimerLeftOutIsBlank() {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(2, 3_100_000)], mapping: identity, cars: all)
        #expect(mapped.rows.map(\.timeUs) == [3_000_000, 3_100_000, nil, nil])
        #expect(mapped.rows.map(\.lane) == [1, 2, 3, 4])
    }

    @Test func aTimerEntryWithoutATimeIsBlankEvenWithAPlace() {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(2, nil, place: 2)], mapping: identity, cars: [1: 11, 2: 12])
        #expect(
            mapped.rows == [.init(lane: 1, entryID: 11, timeUs: 3_000_000), .init(lane: 2, entryID: 12, timeUs: nil)])
        #expect(mapped.flags.isEmpty)
    }

    @Test func aTimeInAnEmptyLaneIsFlaggedAndNotStored() {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(2, 3_100_000), sensor(3, 2_900_000)],
            mapping: identity, cars: [1: 11, 2: 12])
        #expect(mapped.rows.map(\.lane) == [1, 2])
        #expect(mapped.flags == [.timeInEmptyLane(lane: 3, timeUs: 2_900_000)])
    }

    @Test func aBlankReadingInAnEmptyLaneIsNotFlagged() {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(3, nil)], mapping: identity, cars: [1: 11])
        #expect(mapped.flags.isEmpty)
    }

    @Test func aSensorOutsideTheMappingIsFlaggedWhenItHasATime() throws {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(9, 2_000_000), sensor(8, nil)], mapping: identity, cars: [1: 11])
        #expect(mapped.rows == [.init(lane: 1, entryID: 11, timeUs: 3_000_000)])
        #expect(mapped.flags == [.unmappedSensor(9)])
    }

    @Test func theFirstReadingOfARepeatedSensorWins() {
        let mapped = TimerResultMapper.map(
            [sensor(1, 3_000_000), sensor(1, 2_000_000)], mapping: identity, cars: [1: 11])
        #expect(mapped.rows == [.init(lane: 1, entryID: 11, timeUs: 3_000_000)])
    }

    @Test func noCarsGiveNoRows() {
        let mapped = TimerResultMapper.map([sensor(1, 3_000_000)], mapping: identity, cars: [:])
        #expect(mapped.rows.isEmpty)
        #expect(mapped.flags == [.timeInEmptyLane(lane: 1, timeUs: 3_000_000)])
    }

    @Test func anEmptyResultBlanksEveryCar() {
        let mapped = TimerResultMapper.map([], mapping: identity, cars: [2: 12])
        #expect(mapped.rows == [.init(lane: 2, entryID: 12, timeUs: nil)])
    }
}

import Testing

@testable import DerbyEngine

@Suite("EngineTimerLaneMapping")
struct EngineTimerLaneMappingTests {
    @Test(arguments: 1...4)
    func defaultMappingIsIdentity(laneCount: Int) {
        let mapping = TimerLaneMapping(laneCount: laneCount)
        #expect(mapping.sensors == Array(1...laneCount))
        for lane in 1...laneCount {
            #expect(mapping.sensor(forLane: lane) == lane)
            #expect(mapping.lane(forSensor: lane) == lane)
        }
    }

    @Test func lookupsOutsideTheMappingAreNil() {
        let mapping = TimerLaneMapping(laneCount: 3)
        #expect(mapping.sensor(forLane: 0) == nil)
        #expect(mapping.sensor(forLane: 4) == nil)
        #expect(mapping.lane(forSensor: 4) == nil)
    }

    @Test func choosingAnUnusedSensorReplacesTheLanesSensor() throws {
        let mapping = try #require(TimerLaneMapping(laneCount: 4).assigning(sensor: 7, toLane: 2))
        #expect(mapping.sensors == [1, 7, 3, 4])
        #expect(mapping.lane(forSensor: 2) == nil)
    }

    @Test func choosingASensorInUseSwapsTheTwoLanes() throws {
        let mapping = try #require(TimerLaneMapping(laneCount: 4).assigning(sensor: 3, toLane: 1))
        #expect(mapping.sensors == [3, 2, 1, 4])
    }

    @Test func choosingTheLanesOwnSensorChangesNothing() throws {
        let start = TimerLaneMapping(laneCount: 4)
        #expect(start.assigning(sensor: 2, toLane: 2) == start)
    }

    @Test(arguments: 2...4)
    func everySensorStaysUsedOnceAfterAnyChoice(laneCount: Int) throws {
        for lane in 1...laneCount {
            for sensor in 1...(laneCount + 2) {
                let mapping = try #require(
                    TimerLaneMapping(laneCount: laneCount).assigning(sensor: sensor, toLane: lane))
                #expect(Set(mapping.sensors).count == laneCount)
                #expect(mapping.sensor(forLane: lane) == sensor)
            }
        }
    }

    @Test func invalidChoicesAreRefused() {
        let mapping = TimerLaneMapping(laneCount: 4)
        #expect(mapping.assigning(sensor: 1, toLane: 0) == nil)
        #expect(mapping.assigning(sensor: 1, toLane: 5) == nil)
        #expect(mapping.assigning(sensor: 0, toLane: 1) == nil)
        #expect(mapping.assigning(sensor: -1, toLane: 1) == nil)
    }

    @Test func aMappingNeedsDistinctPositiveSensors() {
        #expect(TimerLaneMapping(sensors: [1, 1]) == nil)
        #expect(TimerLaneMapping(sensors: [1, 0]) == nil)
        #expect(TimerLaneMapping(sensors: [2, 1])?.sensors == [2, 1])
        #expect(TimerLaneMapping(sensors: [])?.sensors == [])
    }

    @Test func resizingKeepsChosenSensorsAndFillsWithUnusedOnes() throws {
        let mapping = try #require(TimerLaneMapping(sensors: [2, 1]))
        #expect(mapping.resized(to: 4).sensors == [2, 1, 3, 4])
        #expect(mapping.resized(to: 1).sensors == [2])
        #expect(mapping.resized(to: 2) == mapping)
        let gap = try #require(TimerLaneMapping(sensors: [1, 3]))
        #expect(gap.resized(to: 3).sensors == [1, 3, 2])
    }
}

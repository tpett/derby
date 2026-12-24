import Testing

@testable import DerbyTimer

@Test(arguments: [
    ("3.001", TimeUnit.seconds, 3_001_000),
    ("3001", .milliseconds, 3_001_000),
    ("3001.5", .milliseconds, 3_001_500),
    ("30012", .tenthsOfMillisecond, 3_001_200),
    ("3.00123", .seconds, 3_001_230),
    ("3.1234567", .seconds, 3_123_456),
    ("3001234", .microseconds, 3_001_234),
    (".5", .seconds, 500_000),
])
func decimalTextScalesByUnit(text: String, unit: TimeUnit, expected: Int) {
    #expect(TimerTime.microseconds(fromDecimal: Array(text.utf8), unit: unit) == expected)
}

@Test(arguments: ["", ".", "1.2.3", "x", "-1", "99999999999999999999"])
func malformedOrOverflowingDecimalTextIsRejected(text: String) {
    #expect(TimerTime.microseconds(fromDecimal: Array(text.utf8), unit: .seconds) == nil)
}

@Test func laneMapReversesThenOffsets() {
    let reversed = LaneMap(reversed: true, laneCount: 4, offset: 0)
    #expect([1, 2, 3, 4].map(reversed.sensor(forTimerLane:)) == [4, 3, 2, 1])
    #expect(LaneMap(reversed: false, laneCount: 4, offset: -1).sensor(forTimerLane: 1) == 0)
    #expect(LaneMap(reversed: false, laneCount: 4, offset: 1).sensor(forTimerLane: 4) == 5)
    #expect(LaneMap().sensor(forTimerLane: 7) == 7)
}

@Test func laneMapInverseGivesBackTheTimerLane() {
    for map in [
        LaneMap(), LaneMap(reversed: true, laneCount: 6, offset: 0), LaneMap(reversed: true, laneCount: 6, offset: 2),
    ] {
        for lane in 1...6 {
            #expect(map.timerLane(forSensor: map.sensor(forTimerLane: lane)!) == lane)
        }
    }
}

@Test func reversedMapRejectsALaneOutsideTheTrack() {
    let map = LaneMap(reversed: true, laneCount: 4, offset: 0)
    #expect(map.sensor(forTimerLane: 5) == nil)
    #expect(map.sensor(forTimerLane: 0) == nil)
}

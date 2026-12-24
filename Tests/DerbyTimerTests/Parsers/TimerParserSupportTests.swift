import Foundation
import Testing

@testable import DerbyTimer

@Test(arguments: [
    ("3.001", 3_001_000), ("0.000", 0), ("9.999", 9_999_000), ("12", 12_000_000),
    ("3.1", 3_100_000), ("3.123456", 3_123_456), (".5", 500_000), ("3.", 3_000_000),
])
func secondsTextConvertsToIntegerMicroseconds(text: String, expected: Int) {
    #expect(TimerTime.microseconds(fromSeconds: text) == expected)
}

@Test(arguments: ["", ".", "-1.000", "+1.000", "1.2.3", "abc", "3.1234567", " 3.0", "1e3", "٣.٠"])
func malformedSecondsTextIsRejected(text: String) {
    #expect(TimerTime.microseconds(fromSeconds: text) == nil)
}

@Test func secondsTextOverflowIsRejectedNotTrapped() {
    #expect(TimerTime.microseconds(fromSeconds: "9223372036854775807") == nil)
    #expect(TimerTime.microseconds(fromSeconds: "9223372036855.000000") == nil)
    #expect(TimerTime.microseconds(fromSeconds: "99999999999999999999.0") == nil)
}

@Test(arguments: [(0, true), (9_999_000, true), (1, false), (3_001_000, false), (9_998_999, false)])
func noTimeSentinels(us: Int, isNoTime: Bool) {
    #expect(TimerTime.isNoTime(microseconds: us) == isNoTime)
}

@Test func feedTurnsSentinelTimesIntoNoTimeAndKeepsPlace() {
    var parser = SyntheticLineParser()
    let events = parser.feed(Data("RESULT 1=3.001 2=0.000 3=9.999 4=P2\r\n".utf8))
    #expect(
        events == [
            .result([
                LaneResult(lane: 1, time: 3_001_000, place: nil),
                LaneResult(lane: 2, time: nil, place: nil),
                LaneResult(lane: 3, time: nil, place: nil),
                LaneResult(lane: 4, time: nil, place: 2),
            ])
        ])
}

@Test func feedLeavesSentinelLookalikesAlone() {
    var parser = SyntheticLineParser()
    let events = parser.feed(Data("RESULT 1=9.998 2=0.001 3=10.000\r\n".utf8))
    #expect(
        events == [
            .result([
                LaneResult(lane: 1, time: 9_998_000, place: nil),
                LaneResult(lane: 2, time: 1_000, place: nil),
                LaneResult(lane: 3, time: 10_000_000, place: nil),
            ])
        ])
}

@Test func sentinelWithPlaceGivenByTimerKeepsPlace() {
    let raw = LaneResult(lane: 2, time: 9_999_000, place: 4)
    #expect(raw.applyingNoTimeRule() == LaneResult(lane: 2, time: nil, place: 4))
}

@Test func lineBufferJoinsChunksAndSplitsOnAnyTerminator() {
    var buffer = LineBuffer()
    #expect(buffer.append(Data("GA".utf8)).isEmpty)
    #expect(buffer.append(Data("TE\r\nHEL".utf8)) == ["GATE"])
    #expect(buffer.append(Data("LO x\r\n\r\n\nA\rB\n".utf8)) == ["HELLO x", "A", "B"])
}

@Test func lineBufferClearDropsPartialLine() {
    var buffer = LineBuffer()
    _ = buffer.append(Data("GA".utf8))
    buffer.clear()
    #expect(buffer.append(Data("TE\r\n".utf8)) == ["TE"])
}

@Test func lineBufferDropsAnUnterminatedFlood() {
    var buffer = LineBuffer()
    #expect(buffer.append(Data(repeating: 0x41, count: LineBuffer.maximumLineLength + 1)).isEmpty)
    #expect(buffer.append(Data("\r\nOK\r\n".utf8)) == ["OK"])
}

@Test func lineBufferToleratesNonUTF8Bytes() {
    var buffer = LineBuffer()
    #expect(buffer.append(Data([0xFF, 0x41, 0x0D])).count == 1)
}

@Test(arguments: ["9.9990", "9.999000", "09.999", "0", "0.0000", "00.000", ".0"])
func sentinelEquivalentSpellingsAreNoTime(text: String) throws {
    let us = try #require(TimerTime.microseconds(fromSeconds: text))
    #expect(TimerTime.isNoTime(microseconds: us))
}

@Test func secondsTextAcceptsExactlyIntMax() {
    #expect(TimerTime.microseconds(fromSeconds: "9223372036854.775807") == Int.max)
    #expect(TimerTime.microseconds(fromSeconds: "9223372036854.775808") == nil)
    #expect(TimerTime.microseconds(fromSeconds: "9223372036855") == nil)
    #expect(TimerTime.microseconds(fromSeconds: "9223372036854") == 9_223_372_036_854_000_000)
}

@Test func lineBufferJoinsACrlfSplitAcrossChunks() {
    var buffer = LineBuffer()
    #expect(buffer.append(Data("GATE\r".utf8)) == ["GATE"])
    #expect(buffer.append(Data("\nGATE\r".utf8)) == ["GATE"])
    #expect(buffer.append(Data("\n".utf8)).isEmpty)
}

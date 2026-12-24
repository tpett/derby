import Foundation
import Testing

@testable import DerbyTimer

private func profile(
    entry: String, separator: String = "{ws}", lead: String = "", labels: LaneLabels = .numbers,
    places: PlaceStyle = .auto, decimals: Int? = nil, unit: TimeUnit = .seconds,
    placeFromOrder: Bool = false, map: LaneMap = LaneMap()
) -> CompiledTimerProfile {
    var profile = TimerProfile(id: "t", name: "T")
    profile.timeUnit = unit
    profile.laneMap = map
    profile.rules = [
        LineRule(
            kind: .result, lead: lead,
            result: ResultTemplate(
                entry: entry, separator: separator, laneLabels: labels, placeStyle: places,
                timeDecimals: decimals, placeFromOrder: placeFromOrder))
    ]
    return try! profile.compiled()
}

private func outcome(_ compiled: CompiledTimerProfile, _ line: String) -> FrameOutcome {
    compiled.evaluate(frame: Array(line.utf8))
}

private func lanes(_ outcome: FrameOutcome) -> [LaneResult] {
    if case .result(let lanes) = outcome { return lanes }
    Issue.record("expected a result, got \(outcome)")
    return []
}

@Test func equalsSeparatedLettersWithPlaceCharacters() {
    let compiled = profile(entry: "{lane}={time}{place?}", labels: .upperLetters, places: .bang)
    #expect(
        lanes(outcome(compiled, "A=3.001! B=3.002\" C=3.003# D=3.004$"))
            == [
                LaneResult(lane: 1, time: 3_001_000, place: 1), LaneResult(lane: 2, time: 3_002_000, place: 2),
                LaneResult(lane: 3, time: 3_003_000, place: 3), LaneResult(lane: 4, time: 3_004_000, place: 4),
            ])
}

@Test func anAbsentOptionalPlaceLeavesThePlaceEmpty() {
    let compiled = profile(entry: "{lane}={time}{place?}", labels: .upperLetters, places: .lowerLetters)
    #expect(
        lanes(outcome(compiled, "A=1.345a B=9.999  C=1.432b "))
            == [
                LaneResult(lane: 1, time: 1_345_000, place: 1), LaneResult(lane: 2, time: nil, place: nil),
                LaneResult(lane: 3, time: 1_432_000, place: 2),
            ])
}

@Test func autoLabelsAcceptDigitsOrEitherCaseLetters() {
    let compiled = profile(entry: "{lane}={time}{place?}", labels: .auto, places: .auto)
    #expect(lanes(outcome(compiled, "a=1.000C b=2.000A")).map(\.place) == [3, 1])
    #expect(lanes(outcome(compiled, "12=1.000")).map(\.lane) == [12])
}

@Test func digitPlacesFollowAFixedNumberOfDecimals() {
    let compiled = profile(entry: "{lane}={time}{place}", labels: .numbers, places: .numbers, decimals: 3)
    #expect(
        lanes(outcome(compiled, "1=0.8513 2=0.4972"))
            == [LaneResult(lane: 1, time: 851_000, place: 3), LaneResult(lane: 2, time: 497_000, place: 2)])
}

@Test func linkAcceptsEqualsOrSpaces() {
    let compiled = profile(entry: "{lane}{link}{time}", placeFromOrder: true)
    let expected = [
        LaneResult(lane: 3, time: 2_882_000, place: 1), LaneResult(lane: 1, time: 3_510_900, place: 2),
    ]
    #expect(lanes(outcome(compiled, "3 2.882 1 3.5109")) == expected)
    #expect(lanes(outcome(compiled, "3=2.882 1=3.5109")) == expected)
    #expect(lanes(outcome(compiled, "3 = 2.882   1 =3.5109")) == expected)
}

@Test func leadAndWordTokensSkipDecoration() {
    let compiled = profile(entry: "Lane {lane}{link}{time}{ws?}{word?}", separator: "{ws?}")
    #expect(
        lanes(outcome(compiled, "Lane 3 3.2437 Win"))
            == [LaneResult(lane: 3, time: 3_243_700, place: nil)])
    #expect(lanes(outcome(compiled, "Lane 5 3.6782")).map(\.lane) == [5])
}

@Test func timeUnitsScaleToMicroseconds() {
    #expect(
        lanes(outcome(profile(entry: "{lane}:{time}", unit: .milliseconds), "1:3001 2:3002.5")).map(\.time) == [
            3_001_000, 3_002_500,
        ])
    #expect(
        lanes(outcome(profile(entry: "{lane}:{time}", unit: .tenthsOfMillisecond), "1:30012")).map(\.time) == [
            3_001_200
        ])
}

@Test func theLaneMapRewritesTimerLanesToSensors() {
    let compiled = profile(entry: "{lane}={time}", map: LaneMap(reversed: true, laneCount: 4, offset: 0))
    #expect(lanes(outcome(compiled, "1=3.000 4=4.000")).map(\.lane) == [4, 1])
    let offset = profile(entry: "{lane}={time}", map: LaneMap(reversed: false, laneCount: 4, offset: 1))
    #expect(lanes(outcome(offset, "0=3.000")).map(\.lane) == [1])
}

@Test func timesAtOrAboveTheThresholdBecomeNoTime() {
    var template = profile(entry: "{lane}={time}")
    #expect(lanes(outcome(template, "1=9.999 2=9.998")).map(\.time) == [nil, 9_998_000])
    var custom = TimerProfile(id: "t", name: "T")
    custom.noTimeAtOrAbove = nil
    custom.rules = [LineRule(kind: .result, result: ResultTemplate(entry: "{lane}={time}"))]
    template = try! custom.compiled()
    #expect(lanes(outcome(template, "1=9.999")).map(\.time) == [9_999_000])
}

@Test(arguments: [
    ("A=3.001", 1, "Expected a lane number but found `A`."),
    ("1=3.001 2", 10, "Expected `=` but the line ended."),
    ("1=x", 3, "Expected a time such as 3.142 but found `x`."),
    ("1=3.001,2=3.002", 8, "Expected a space between results but found `,`."),
    ("1=3.001 1=3.002", 9, "Lane 1 appears twice in one line."),
])
func aMalformedResultLineNamesTheColumnAndWhatWasExpected(line: String, column: Int, message: String) {
    let compiled = profile(entry: "{lane}={time}")
    #expect(outcome(compiled, line) == .failed(FrameFailure(column: column, message: message)))
}

@Test func linesThatNoRuleClaimsAreUnmatchedAndFailuresAreFirstReported() {
    var custom = TimerProfile(id: "t", name: "T")
    custom.rules = [
        LineRule(kind: .gate, lead: "GO", exact: true),
        LineRule(kind: .model, lead: "HELLO "),
        LineRule(kind: .ignore, lead: "#"),
        LineRule(kind: .result, lead: "R ", result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .resultPart, lead: "P ", result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .resultEnd, lead: "END", exact: true),
    ]
    let compiled = try! custom.compiled()
    #expect(outcome(compiled, "GO") == .gate)
    #expect(outcome(compiled, "GO!") == .unmatched)
    #expect(outcome(compiled, "HELLO Timer 2") == .model("Timer 2"))
    #expect(outcome(compiled, "HELLO ") == .unmatched)
    #expect(outcome(compiled, "# note") == .ignored)
    #expect(lanes(outcome(compiled, "R 1=3.000")).count == 1)
    #expect(outcome(compiled, "P 2=3.500") == .part([LaneResult(lane: 2, time: 3_500_000, place: nil)]))
    #expect(outcome(compiled, "END") == .end)
    #expect(outcome(compiled, "whatever") == .unmatched)
    #expect(
        outcome(compiled, "R junk")
            == .failed(FrameFailure(column: 3, message: "Expected a lane number but found `j`.")))
}

@Test func laterRulesCanClaimALineAnEarlierResultRuleRejected() {
    var custom = TimerProfile(id: "t", name: "T")
    custom.rules = [
        LineRule(kind: .result, result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .model, lead: "v"),
    ]
    #expect(try! custom.compiled().evaluate(frame: Array("v2.0".utf8)) == .model("2.0"))
}

@Test func framesAreReadAsLatin1SoHighBytesMatchLiterals() {
    var custom = TimerProfile(id: "t", name: "T")
    custom.rules = [LineRule(kind: .result, lead: "\\xA7", result: ResultTemplate(entry: "{lane}={time}"))]
    let compiled = try! custom.compiled()
    #expect(lanes(compiled.evaluate(frame: [0xA7, 0x31, 0x3D, 0x33])).map(\.lane) == [1])
}

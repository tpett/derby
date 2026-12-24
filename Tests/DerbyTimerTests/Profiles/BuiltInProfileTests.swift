import Foundation
import Testing

@testable import DerbyTimer

private func fixture(_ name: String) throws -> String {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/synthetic")
    return try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
}

private func replay(_ profile: TimerProfile, _ log: String) throws -> [ParserEvent] {
    try ParserReplay.run(log: try fixture(log), parser: ProfileTimerParser(profile: profile))
}

private func lane(_ lane: Int, _ time: Int?, _ place: Int?) -> LaneResult {
    LaneResult(lane: lane, time: time, place: place)
}

@Test func fastTrackLogReplaysIncludingEmptyLanesAndTheOldLineEnding() throws {
    #expect(
        try replay(BuiltInTimerProfiles.fastTrack, "fast-track-k-series.log") == [
            .result([lane(1, 3_001_000, 1), lane(2, 3_002_000, 2), lane(3, 3_003_000, 3), lane(4, 3_004_000, 4)]),
            .result([lane(1, 3_101_000, 1), lane(2, 3_250_000, 2), lane(3, nil, nil), lane(4, nil, nil)]),
            .result([lane(1, 3_201_000, 1), lane(2, 3_202_000, 2), lane(3, 3_203_000, 3), lane(4, 3_204_000, 4)]),
        ])
}

@Test func champAndSmartLineLogReplaysThreeDecimalsFourDecimalsAndForcedEnds() throws {
    #expect(
        try replay(BuiltInTimerProfiles.champSmartLine, "champ-smartline.log") == [
            .result([lane(1, 851_000, 3), lane(2, 497_000, 2), lane(3, 266_000, 1), lane(4, 976_000, 4)]),
            .result([lane(1, 851_000, 3), lane(2, 497_000, 2), lane(3, 266_000, 1), lane(4, nil, nil)]),
            .result([lane(1, 1_345_300, 1), lane(2, nil, nil), lane(3, 1_432_400, 2), lane(4, nil, nil)]),
        ])
}

@Test func dtxLogGivesPlacesByOrderOfArrival() throws {
    #expect(
        try replay(BuiltInTimerProfiles.dtx000, "dtx000.log") == [
            .result([lane(1, 1_123_400, 1), lane(2, 2_234_500, 2), lane(3, 3_345_600, 3)]),
            .result([lane(2, 898_400, 1), lane(1, 1_232_600, 2), lane(4, 1_328_300, 3), lane(3, 1_533_900, 4)]),
        ])
}

@Test func pdtLogReportsTheStartMessageAsGateOpenedAndIgnoresTheReadyReply() throws {
    #expect(
        try replay(BuiltInTimerProfiles.pdt, "pdt.log") == [
            .gateOpened,
            .result([lane(1, 3_000_100, nil), lane(2, 3_050_200, nil), lane(3, nil, nil), lane(4, 3_100_300, nil)]),
        ])
}

@Test func fastTrackArmMasksEveryLaneWithoutACar() throws {
    let parser = try ProfileTimerParser(profile: BuiltInTimerProfiles.fastTrack)
    #expect(parser.armCommand(lanes: [1, 3]).map { String(decoding: $0, as: UTF8.self) } == "MG\rMB\rMD\rME\rMF\r")
    #expect(parser.armCommand(lanes: [1, 2, 3, 4, 5, 6]).map { String(decoding: $0, as: UTF8.self) } == "MG\r")
    #expect(parser.resetCommand == nil)
    #expect(parser.forceEndCommand == Data("RA\r".utf8))
}

@Test func champArmClearsMasksMasksEmptyLanesThenRequestsResults() throws {
    let parser = try ProfileTimerParser(profile: BuiltInTimerProfiles.champSmartLine)
    let arm = parser.armCommand(lanes: [1, 2, 4]).map { String(decoding: $0, as: UTF8.self) }
    #expect(arm == "om0\rom3\rom5\rom6\rom7\rom8\rrg\r")
    #expect(parser.resetCommand == Data("r\r".utf8))
    #expect(parser.forceEndCommand == Data("ra\r".utf8))
}

@Test func armCommandsUseTheTimersOwnLaneWhenTheLaneMapIsReversed() throws {
    var profile = BuiltInTimerProfiles.fastTrack
    profile.laneMap = LaneMap(reversed: true, laneCount: 4, offset: 0)
    profile.commands.arm?.maskLaneCount = 4
    let parser = try ProfileTimerParser(profile: profile)
    #expect(parser.armCommand(lanes: [1, 2]).map { String(decoding: $0, as: UTF8.self) } == "MG\rMA\rMB\r")
}

@Test func connectCommandIsSentOnlyWhenTheProfileHasOne() throws {
    var profile = BuiltInTimerProfiles.dtx000
    #expect(try ProfileTimerParser(profile: profile).connectCommand == nil)
    profile.commands.connect = "RV\\r"
    #expect(try ProfileTimerParser(profile: profile).connectCommand == Data("RV\r".utf8))
}

@Test func perLaneLinesAccumulateUntilTheEndLineThenArriveAsOneResult() throws {
    var profile = TimerProfile(id: "verbose", name: "Verbose")
    profile.framing.terminators = ["\\r\\n"]
    profile.rules = [
        LineRule(kind: .ignore, lead: "Ready"),
        LineRule(kind: .gate, lead: "They're off!", exact: true),
        LineRule(kind: .resultPart, lead: "Lane ", result: ResultTemplate(entry: "{lane}{link}{time}{ws?}{word?}")),
        LineRule(kind: .resultEnd, lead: "Race Over", exact: true),
    ]
    var parser = try ProfileTimerParser(profile: profile)
    let wire =
        "Ready to Start Race\r\nThey're off!\r\nLane 3 3.2437 Win\r\nLane 5 3.6782 Place\r\nLane 1 3.6917 Show\r\nLane 2 3.8361\r\nRace Over\r\n"
    let events = parser.feed(Data(wire.utf8))
    #expect(
        events == [
            .gateOpened,
            .result([
                lane(3, 3_243_700, nil), lane(5, 3_678_200, nil), lane(1, 3_691_700, nil), lane(2, 3_836_100, nil),
            ]),
        ])
    #expect(parser.feed(Data("Race Over\r\n".utf8)).isEmpty)
}

@Test func aNewGateDropsLaneLinesLeftOverFromAnAbandonedHeat() throws {
    var profile = TimerProfile(id: "verbose", name: "Verbose")
    profile.rules = [
        LineRule(kind: .gate, lead: "GO", exact: true),
        LineRule(kind: .resultPart, lead: "L", result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .resultEnd, lead: "END", exact: true),
    ]
    var parser = try ProfileTimerParser(profile: profile)
    #expect(
        parser.feed(Data("L1=3.0\nGO\nL2=4.0\nEND\n".utf8)) == [.gateOpened, .result([lane(2, 4_000_000, nil)])])
}

@Test func discardPartialInputForgetsBufferedBytesAndPendingLaneLines() throws {
    var profile = TimerProfile(id: "v", name: "V")
    profile.rules = [
        LineRule(kind: .resultPart, lead: "L", result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .resultEnd, lead: "END", exact: true),
    ]
    var parser = try ProfileTimerParser(profile: profile)
    _ = parser.feed(Data("L1=3.0\nL2=4".utf8))
    parser.discardPartialInput()
    #expect(parser.feed(Data(".0\nEND\n".utf8)).isEmpty)
}

@Test func theNoTimeRuleStillAppliesToZeroTimes() throws {
    var parser = try ProfileTimerParser(profile: BuiltInTimerProfiles.dtx000)
    #expect(parser.feed(Data("1 0.0000 2 3.1000\r\n".utf8)) == [.result([lane(1, nil, 1), lane(2, 3_100_000, 2)])])
}

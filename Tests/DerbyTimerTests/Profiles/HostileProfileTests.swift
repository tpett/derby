import Foundation
import Testing

@testable import DerbyTimer

private func minimal() -> TimerProfile {
    var profile = TimerProfile(id: "t", name: "T")
    profile.rules = [LineRule(kind: .result, result: ResultTemplate(entry: "{lane}={time}"))]
    return profile
}

private func partial() -> TimerProfile {
    var profile = TimerProfile(id: "p", name: "P")
    profile.rules = [
        LineRule(kind: .resultPart, lead: "L", result: ResultTemplate(entry: "{lane}={time}")),
        LineRule(kind: .resultEnd, lead: "END", exact: true),
    ]
    return profile
}

@Test func aHugeTerminatorIsRefusedByValidationAndHarmlessToTheFramer() throws {
    var profile = minimal()
    profile.framing.terminators = [String(repeating: "A", count: 5000)]
    #expect(
        profile.validate().contains(
            ProfileIssue(field: "framing.terminators", message: "A terminator can be at most 16 bytes.")))
    var framer = try ProfileFramer(framing: profile.framing)
    _ = framer.append(Data(repeating: 0x42, count: 30_000))
    #expect(framer.pendingCount <= 5000)
}

@Test func tooManyTerminatorsAndLongMarkersAreRefused() {
    var profile = minimal()
    profile.framing.terminators = Array(repeating: "\\n", count: 9)
    #expect(
        profile.validate().contains(ProfileIssue(field: "framing.terminators", message: "Use at most 8 terminators.")))
    profile.framing = ProfileFraming(kind: .startEnd, start: String(repeating: "x", count: 17), end: "\\x03")
    #expect(
        profile.validate().contains(
            ProfileIssue(field: "framing.start", message: "Start bytes can be at most 16 bytes.")))
}

@Test func laneMapArithmeticNeverOverflows() {
    let huge = LaneMap(reversed: false, laneCount: 4, offset: Int.max)
    #expect(huge.sensor(forTimerLane: 1) == nil)
    #expect(LaneMap(reversed: false, laneCount: 4, offset: Int.min).timerLane(forSensor: 1) == nil)
    #expect(LaneMap(reversed: true, laneCount: 4, offset: 1).timerLane(forSensor: Int.min) == nil)
    var profile = minimal()
    profile.laneMap = huge
    #expect(
        profile.validate().contains(
            ProfileIssue(field: "laneMap.offset", message: "Lane offset must be between -1000 and 1000.")))
}

@Test func anAbsurdNoTimeLimitIsRefused() {
    var profile = minimal()
    profile.noTimeAtOrAbove = Int.max
    #expect(
        profile.validate().contains(
            ProfileIssue(field: "noTimeAtOrAbove", message: "The no-time limit can be at most one hour.")))
}

@Test func aTemplateOnANonResultRuleIsRefusedWithoutLeakingAnInternalError() {
    var profile = minimal()
    profile.rules.append(LineRule(kind: .gate, lead: "G", result: ResultTemplate(entry: "{bad")))
    #expect(
        profile.validate().contains(
            ProfileIssue(field: "rules[1].result", message: "Only result rules take an entry template.")))
    #expect(throws: ProfileValidationError.self) { try profile.compiled() }
}

@Test func anUnreadablePartLineDropsTheWholeResultAndSaysSo() throws {
    var parser = try ProfileTimerParser(profile: partial())
    #expect(parser.feed(Data("L1=3.0\nL2=x\nEND\n".utf8)).isEmpty)
    let messages = parser.takeDiagnostics().map(\.message)
    #expect(messages.count == 2)
    #expect(messages[0].hasPrefix("Could not read `L2=x`: Expected a time such as 3.142"))
    #expect(messages[1] == "A result was dropped because one of its lines could not be read.")
    #expect(parser.takeDiagnostics().isEmpty)
    #expect(
        parser.feed(Data("L1=3.0\nEND\n".utf8)) == [.result([LaneResult(lane: 1, time: 3_000_000, place: nil)])])
}

@Test func theSameLaneInTwoPartLinesDropsTheResult() throws {
    var parser = try ProfileTimerParser(profile: partial())
    #expect(parser.feed(Data("L1=3.0\nL1=3.5\nEND\n".utf8)).isEmpty)
    #expect(parser.takeDiagnostics().map(\.message).first == "Lane 1 appeared twice in one result.")
}

@Test func moreLanesThanTheLimitAreReportedNotTruncated() throws {
    var parser = try ProfileTimerParser(profile: partial())
    let lines = (1...70).map { "L\($0)=3.0\n" }.joined() + "END\n"
    #expect(parser.feed(Data(lines.utf8)).isEmpty)
    #expect(parser.takeDiagnostics().map(\.message).contains("A result can hold at most 64 lanes."))
}

@Test func diagnosticsPerReadAreBounded() throws {
    var parser = try ProfileTimerParser(profile: BuiltInTimerProfiles.fastTrack)
    _ = parser.feed(Data(String(repeating: "junk\n", count: 500).utf8))
    #expect(parser.takeDiagnostics().count <= ProfileTimerParser.maximumDiagnostics)
}

@Test func unreadableLinesReachTheAdapterAsWarningsAndNeverAsResults() async throws {
    let link = FakeSerialLink()
    let adapter = try SerialTimerAdapter(link: link, profile: partial())
    let reader = EventReader(adapter)
    try await adapter.connect()
    _ = await reader.next(1)
    link.inject("L1=3.0\nL2=x\nEND\n")
    let events = await reader.next(3)
    #expect(events.contains { if case .result = $0 { true } else { false } } == false)
    #expect(
        events.contains(.unreadable("Could not read `L2=x`: Expected a time such as 3.142 but found `x`. (column 4)")))
}

@Test func resetDropsBufferedBytesAndPartialResultsEvenWithoutAResetCommand() async throws {
    let link = FakeSerialLink()
    let adapter = try SerialTimerAdapter(link: link, profile: partial())
    let reader = EventReader(adapter)
    try await adapter.connect()
    _ = await reader.next(1)
    link.inject("L1=3.0\nL2=4")
    _ = await reader.next(1)
    try await adapter.reset()
    link.inject(".0\nL3=5.0\nEND\n")
    let events = await reader.next(2)
    #expect(events.contains(.result([LaneResult(lane: 3, time: 5_000_000, place: nil)])))
    #expect(!events.contains { if case .result(let lanes) = $0 { lanes.count > 1 } else { false } })
}

@Test func armAlsoStartsEachHeatFromAnEmptyAccumulator() async throws {
    let link = FakeSerialLink()
    let adapter = try SerialTimerAdapter(link: link, profile: partial())
    let reader = EventReader(adapter)
    try await adapter.connect()
    _ = await reader.next(1)
    link.inject("L1=3.0\n")
    _ = await reader.next(1)
    try await adapter.arm(lanes: [1, 2])
    link.inject("L2=4.0\nEND\n")
    #expect(
        await reader.next(2).last == .result([LaneResult(lane: 2, time: 4_000_000, place: nil)]))
}

@Test func anOverlongDroppedLineAlsoDropsTheResultItBelongedTo() throws {
    var parser = try ProfileTimerParser(profile: partial())
    let junk = String(repeating: "x", count: ProfileFramer.maximumFrameLength + 1)
    #expect(parser.feed(Data(("L1=3.0\n" + junk + "\nL2=4.0\nEND\n").utf8)).isEmpty)
    let messages = parser.takeDiagnostics().map(\.message)
    #expect(messages.first == "A line longer than 4096 bytes was dropped.")
    #expect(messages.contains("A result was dropped because one of its lines could not be read."))
}

@Test func theTesterAlsoDropsAResultWithAnOverlongLine() {
    let junk = String(repeating: "x", count: ProfileFramer.maximumFrameLength + 1)
    let report = ProfileTester.test(
        profile: partial(), bytes: Data(("L1=3.0\n" + junk + "\nL2=4.0\nEND\n").utf8))
    #expect(report.heats.isEmpty)
}

@Test func laneMapSurvivesAnEnormousLaneCount() {
    let map = LaneMap(reversed: true, laneCount: Int.max, offset: 0)
    #expect(map.sensor(forTimerLane: 1) == nil)
    #expect(map.timerLane(forSensor: 1) == nil)
}

@Test func replayIgnoresBytesAfterADisconnectUntilTheNextOpen() throws {
    let log = """
        2026-12-23T04:26:40.000Z evt opened /dev/cu.a
        2026-12-23T04:26:41.000Z rx 5B 41 3D 33 2E 30 |A=3.0|
        2026-12-23T04:26:42.000Z evt disconnected by request
        2026-12-23T04:26:43.000Z rx 5B 30 31 21 0D 0A |01!..|
        """
    let segments = try CaptureInput.segments(fromLog: log)
    #expect(segments == [Data("A=3.0".utf8)])
    #expect(ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, segments: segments).heats.isEmpty)
}

import Foundation
import Testing

@testable import DerbyTimer

private func fixture(_ name: String) throws -> String {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/synthetic")
    return try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
}

@Test func fullHeatLogReplaysToModelGateAndResult() throws {
    let events = try ParserReplay.run(log: try fixture("full-heat.log"), parser: SyntheticLineParser())
    #expect(
        events == [
            .model("SYN-1 v1.2"),
            .gateOpened,
            .result([
                LaneResult(lane: 1, time: 3_001_000, place: nil),
                LaneResult(lane: 2, time: 3_100_500, place: nil),
                LaneResult(lane: 3, time: 3_250_000, place: nil),
                LaneResult(lane: 4, time: 3_333_333, place: nil),
            ]),
        ])
}

@Test func emptyLaneAndDidNotFinishLogsBecomeNoTime() throws {
    let events = try ParserReplay.run(
        log: try fixture("missing-lanes.log"), parser: SyntheticLineParser())
    #expect(
        events == [
            .gateOpened,
            .result([
                LaneResult(lane: 1, time: 3_001_000, place: nil),
                LaneResult(lane: 2, time: nil, place: nil),
                LaneResult(lane: 3, time: nil, place: nil),
                LaneResult(lane: 4, time: 3_333_000, place: nil),
            ]),
        ])
}

@Test func twoHeatsInARowAndAResendReplayInOrder() throws {
    let events = try ParserReplay.run(
        log: try fixture("two-heats-with-resend.log"), parser: SyntheticLineParser())
    let results = events.compactMap { if case .result(let r) = $0 { r } else { nil } }
    #expect(results.count == 3)
    #expect(results[1] == results[0])
    #expect(results[2].first?.time == 2_900_000)
}

@Test func replayIgnoresTransmittedBytesAndEventLines() throws {
    let log = [
        "2026-12-23T04:26:40.000Z evt opened",
        "2026-12-23T04:26:40.100Z tx 5B 52 53 54 0D 0A |RST..|",
        "2026-12-23T04:26:40.200Z rx 6B 47 41 54 45 0D 0A |GATE..|",
    ].joined(separator: "\n")
    #expect(try ParserReplay.run(log: log, parser: SyntheticLineParser()) == [.gateOpened])
}

@Test func replayJoinsALineSplitAcrossEntries() throws {
    let log = [
        "2026-12-23T04:26:40.000Z rx 2B 47 41 |GA|",
        "2026-12-23T04:26:40.100Z rx 4B 54 45 0D 0A |TE..|",
    ].joined(separator: "\n")
    #expect(try ParserReplay.run(log: log, parser: SyntheticLineParser()) == [.gateOpened])
}

@Test func replayPropagatesMalformedLogs() {
    #expect(throws: TimerLogError.self) {
        try ParserReplay.run(log: "nonsense", parser: SyntheticLineParser())
    }
}

@Test func replayDropsPartialInputAtEachRecordedConnectionBoundary() throws {
    let log = [
        "2026-12-23T04:26:40.000Z evt opened /dev/cu.synthetic",
        "2026-12-23T04:26:40.100Z rx 2B 47 41 |GA|",
        "2026-12-23T04:26:40.200Z evt disconnected Device removed",
        "2026-12-23T04:26:40.300Z evt closed",
        "2026-12-23T04:26:41.000Z evt opened /dev/cu.synthetic",
        "2026-12-23T04:26:41.100Z rx 3B 54 45 0D |TE.|",
    ].joined(separator: "\n")
    #expect(try ParserReplay.run(log: log, parser: SyntheticLineParser()) == [])
}

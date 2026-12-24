import Foundation
import Testing

@testable import DerbyTimer

private let instant = Date(timeIntervalSince1970: 1_798_000_000.125)
private let stamp = "2026-12-23T04:26:40.125Z"

@Test func byteLinesUseTheSpikeFormat() {
    let data = Data([0x48, 0x45, 0x00, 0xFF, 0x0D])
    #expect(
        TimerLog.line(.inbound, data, at: instant) == "\(stamp) rx 5B 48 45 00 FF 0D |HE...|")
    #expect(TimerLog.line(.outbound, Data("RST".utf8), at: instant) == "\(stamp) tx 3B 52 53 54 |RST|")
}

@Test func emptyAndEventLines() {
    #expect(TimerLog.line(.inbound, Data(), at: instant) == "\(stamp) rx 0B  ||")
    #expect(TimerLog.eventLine("opened /dev/cu.x", at: instant) == "\(stamp) evt opened /dev/cu.x")
}

@Test func formattedLinesParseBackToTheSameEntries() throws {
    let data = Data([0x7C, 0x20, 0x00, 0xFF])
    let text =
        [
            TimerLog.eventLine("opened", at: instant),
            TimerLog.line(.inbound, data, at: instant),
            TimerLog.line(.outbound, Data(), at: instant),
            TimerLog.line(.outbound, Data("A B".utf8), at: instant),
        ].joined(separator: "\n") + "\n"
    #expect(
        try TimerLog.parse(text) == [
            .event(timestamp: stamp, text: "opened"),
            .bytes(timestamp: stamp, direction: .inbound, data: data),
            .bytes(timestamp: stamp, direction: .outbound, data: Data()),
            .bytes(timestamp: stamp, direction: .outbound, data: Data("A B".utf8)),
        ])
}

@Test(arguments: [
    "garbage",
    "\(stamp) zz 1B 41 |A|",
    "\(stamp) rx 2B 41 |A|",
    "\(stamp) rx 1B 4G |A|",
    "\(stamp) rx 1B 41 42 |A|",
    "\(stamp) rx xB 41 |A|",
    "\(stamp) rx 1B 41",
])
func malformedLogLinesThrowWithTheLineNumber(bad: String) {
    let text = "\(stamp) evt ok\n\(bad)\n"
    #expect(throws: TimerLogError.malformedLine(number: 2)) { try TimerLog.parse(text) }
}

@Test func blankLinesAreSkipped() throws {
    #expect(try TimerLog.parse("\n\(stamp) evt a\n\n").count == 1)
}

@Test func fileLogAppendsLines() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        "derby-\(UUID().uuidString).log")
    defer { try? FileManager.default.removeItem(at: url) }
    let log = try FileTimerLog(url: url)
    log.write(TimerLog.eventLine("one", at: instant))
    log.write(TimerLog.line(.inbound, Data("x".utf8), at: instant))
    let reopened = try FileTimerLog(url: url)
    reopened.write(TimerLog.eventLine("two", at: instant))
    let entries = try TimerLog.parse(String(contentsOf: url, encoding: .utf8))
    #expect(
        entries == [
            .event(timestamp: stamp, text: "one"),
            .bytes(timestamp: stamp, direction: .inbound, data: Data("x".utf8)),
            .event(timestamp: stamp, text: "two"),
        ])
}

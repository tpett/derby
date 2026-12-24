import Foundation
import Testing

@testable import DerbyTimer

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Test func theBuiltInsDigestBinaryJunkWithBoundedStateAndDiagnostics() throws {
    var generator = SplitMix(state: 7)
    let junk = Data((0..<131_072).map { _ in UInt8.random(in: 0...255, using: &generator) })
    for profile in BuiltInTimerProfiles.all {
        var parser = try ProfileTimerParser(profile: profile)
        for start in stride(from: 0, to: junk.count, by: 4096) {
            _ = parser.feed(junk.subdata(in: start..<min(start + 4096, junk.count)))
            #expect(parser.bufferedByteCount <= ProfileFramer.maximumFrameLength, "\(profile.id)")
            #expect(parser.takeDiagnostics().count <= ProfileTimerParser.maximumDiagnostics, "\(profile.id)")
        }
    }
}

@Test func aHugeLineWithoutATerminatorNeverGrowsTheBufferPastTheCap() throws {
    var parser = try ProfileTimerParser(profile: BuiltInTimerProfiles.fastTrack)
    let chunk = Data(repeating: 0x41, count: 1 << 20)
    for _ in 0..<8 { _ = parser.feed(chunk) }
    #expect(parser.bufferedByteCount <= ProfileFramer.maximumFrameLength)
}

@Test func aLongLineOfResultsFailsFastInsteadOfLoopingForever() throws {
    let compiled = try BuiltInTimerProfiles.dtx000.compiled()
    let line = Array(String(repeating: "1 1.000 ", count: 500).utf8.prefix(ProfileFramer.maximumFrameLength))
    let outcome = compiled.evaluate(frame: line)
    guard case .failed = outcome else {
        Issue.record("expected a failure, got \(outcome)")
        return
    }
}

@Test(arguments: [
    "{lane}={time}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{word?}{word?}{word?}{word?}{word?}{word?}",
    "{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{lane}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}{time}{ws?}{ws?}{ws?}{ws?}{ws?}{ws?}",
    "{word?}{word?}{word?}{word?}{word?}{word?}{word?}{word?}{lane}{time}",
])
func hostileTemplatesStayLinearOnLongNearMissInput(entry: String) throws {
    var profile = TimerProfile(id: "h", name: "H")
    profile.rules = [LineRule(kind: .result, result: ResultTemplate(entry: entry, separator: "{ws?}"))]
    let compiled = try profile.compiled()
    let inputs: [[UInt8]] = [
        Array(String(repeating: " ", count: 4000).utf8) + [0x58],
        Array(String(repeating: "x", count: 4000).utf8),
        Array(String(repeating: "1=", count: 2000).utf8),
        Array(String(repeating: "1=1.", count: 1000).utf8),
    ]
    for input in inputs {
        if case .result(let lanes) = compiled.evaluate(frame: input) { #expect(lanes.count <= 64) }
    }
}

@Test func randomBytesNeverTrapOrMisclassifyAsResults() throws {
    var generator = SplitMix(state: 99)
    let compiled = try BuiltInTimerProfiles.champSmartLine.compiled()
    for _ in 0..<2000 {
        let length = Int.random(in: 0...300, using: &generator)
        let frame = (0..<length).map { _ in UInt8.random(in: 0...255, using: &generator) }
        if case .result(let lanes) = compiled.evaluate(frame: frame) {
            #expect(lanes.allSatisfy { $0.lane >= 1 })
        }
    }
}

@Test func extremeNumbersAreRejectedNotTrapped() throws {
    let compiled = try BuiltInTimerProfiles.dtx000.compiled()
    for line in ["1 99999999999999999999999.0", "99999999999999999999 1.0", "1 1.0000000000000000000000"] {
        guard case .failed = compiled.evaluate(frame: Array(line.utf8)) else {
            Issue.record("expected \(line) to fail")
            continue
        }
    }
}

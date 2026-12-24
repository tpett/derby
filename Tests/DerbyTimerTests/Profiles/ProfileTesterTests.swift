import Foundation
import Testing

@testable import DerbyTimer

@Test func testerListsEveryResultAsLaneRowsPerHeat() throws {
    let wire = "A=3.001! B=3.002\" C=0.000\r\nA=3.101! B=3.250\" C=3.300#\r\n"
    let report = ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, bytes: Data(wire.utf8))
    #expect(report.validationIssues.isEmpty)
    #expect(report.heats.count == 2)
    #expect(report.heats[0].map(\.time) == [3_001_000, 3_002_000, nil])
    #expect(report.heats[1].map(\.place) == [1, 2, 3])
    #expect(report.firstFailure == nil)
    #expect(report.lines.map(\.number) == [1, 2])
}

@Test func testerNamesTheFirstFailingLineAndWhy() {
    let wire = "A=3.001! B=3.002\"\r\nA=3.1x1! B=3.250\"\r\nA=1.000!\r\n"
    let report = ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, bytes: Data(wire.utf8))
    #expect(report.heats.count == 2)
    #expect(
        report.firstFailure
            == ProfileTestFailure(
                lineNumber: 2, text: "A=3.1x1! B=3.250\"", column: 6,
                message: "Expected a space between results but found `x`."))
    #expect(
        report.firstFailure?.explanation
            == "Line 2, column 6: Expected a space between results but found `x`.\nA=3.1x1! B=3.250\"\n     ^")
}

@Test func testerReportsInvalidProfilesInsteadOfParsing() {
    var profile = BuiltInTimerProfiles.fastTrack
    profile.serial.dataBits = 9
    let report = ProfileTester.test(profile: profile, bytes: Data("A=1.0\r\n".utf8))
    #expect(!report.validationIssues.isEmpty)
    #expect(report.lines.isEmpty)
}

@Test func testerFlagsBytesThatNeverEndedALineAndMissingIdentification() {
    var profile = BuiltInTimerProfiles.dtx000
    profile.commands.connect = "V\\r"
    profile.expectsIdentification = true
    let report = ProfileTester.test(profile: profile, bytes: Data("1 3.000 2 3.100".utf8))
    #expect(report.lines.isEmpty)
    #expect(report.unterminatedByteCount == 15)
    #expect(report.missingIdentification)
}

@Test func testerCountsUnmatchedLinesSeparatelyFromFailures() {
    var profile = TimerProfile(id: "t", name: "T")
    profile.rules = [LineRule(kind: .result, lead: "R ", result: ResultTemplate(entry: "{lane}={time}"))]
    let report = ProfileTester.test(profile: profile, bytes: Data("noise\r\nR 1=3.0\r\n".utf8))
    #expect(report.unmatchedLineCount == 1)
    #expect(report.firstFailure == nil)
    #expect(report.heats.count == 1)
}

@Test func hexDumpShowsOffsetHexAndAsciiSixteenBytesPerRow() {
    let data = Data("A=3.001! B=3.002\"\r\n".utf8)
    #expect(
        HexDump.lines(data) == [
            "0000  41 3D 33 2E 30 30 31 21 20 42 3D 33 2E 30 30 32  A=3.001! B=3.002",
            "0010  22 0D 0A                                         \"..",
        ])
    #expect(HexDump.lines(Data()).isEmpty)
}

@Test func pastedHexAcceptsSpacesCommasAndZeroXPrefixes() throws {
    #expect(try CaptureInput.bytes(from: "41 3d,0x33\n0D0a", format: .hex) == Data([0x41, 0x3D, 0x33, 0x0D, 0x0A]))
    #expect(throws: CaptureInputError.oddHexDigits) { try CaptureInput.bytes(from: "414", format: .hex) }
    #expect(throws: CaptureInputError.invalidHex("ZZ")) { try CaptureInput.bytes(from: "41 ZZ", format: .hex) }
}

@Test func pastedTextTurnsEscapesIntoBytes() throws {
    #expect(try CaptureInput.bytes(from: "A=3.001!\\r\\n", format: .text) == Data("A=3.001!\r\n".utf8))
    #expect(throws: CaptureInputError.self) { try CaptureInput.bytes(from: "bad\\q", format: .text) }
}

@Test func aSavedTimerLogYieldsItsInboundBytesOnly() throws {
    let log = """
        2026-12-23T04:26:40.001Z evt opened /dev/cu.synthetic
        2026-12-23T04:26:40.100Z tx 2B 72 0D |r.|
        2026-12-23T04:26:41.000Z rx 3B 31 0D 0A |1..|
        """
    #expect(try CaptureInput.bytes(from: log, format: .timerLog) == Data([0x31, 0x0D, 0x0A]))
    #expect(throws: CaptureInputError.self) { try CaptureInput.bytes(from: "garbage", format: .timerLog) }
}

@Test func aSavedLogKeepsConnectionBoundariesSoASplitFrameIsNotMerged() throws {
    let log = """
        2026-12-23T04:26:40.000Z evt opened /dev/cu.a
        2026-12-23T04:26:41.000Z rx 5B 41 3D 33 2E 30 |A=3.0|
        2026-12-23T04:26:42.000Z evt opened /dev/cu.a
        2026-12-23T04:26:43.000Z rx 5B 30 31 21 0D 0A |01!..|
        """
    let segments = try CaptureInput.segments(fromLog: log)
    #expect(segments.count == 2)
    let report = ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, segments: segments)
    #expect(report.heats.isEmpty)
    #expect(report.firstFailure != nil)
    #expect(report.unterminatedByteCount == 0)
}

@Test func retainedRowsAreCappedWhileTotalsKeepCounting() {
    let wire = String(repeating: "A=1.000!\r\n", count: 1500)
    let report = ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, bytes: Data(wire.utf8))
    #expect(report.heats.count == ProfileTester.maximumHeats)
    #expect(report.heatCount == 1500)
    #expect(report.lineCount == 1500)
    #expect(report.lines.count == ProfileTester.maximumLines)
}

@Test func inputBeyondTheByteCapIsCountedAsNotTested() {
    let bytes = Data(repeating: 0x0D, count: ProfileTester.maximumBytes + 10)
    #expect(ProfileTester.test(profile: BuiltInTimerProfiles.fastTrack, bytes: bytes).truncatedBytes == 10)
}

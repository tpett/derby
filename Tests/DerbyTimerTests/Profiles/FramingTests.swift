import Foundation
import Testing

@testable import DerbyTimer

private func framer(_ framing: ProfileFraming) -> ProfileFramer {
    try! ProfileFramer(framing: framing)
}

private func text(_ frames: [[UInt8]]) -> [String] {
    frames.map { String(decoding: $0, as: UTF8.self) }
}

@Test func delimitedFramingSplitsOnAnyTerminatorAndSkipsEmptyFrames() {
    var framer = framer(ProfileFraming(kind: .delimited, terminators: ["\\r", "\\n"]))
    #expect(text(framer.append(Data("one\r\ntwo\n\rthree\r".utf8))) == ["one", "two", "three"])
}

@Test func delimitedFramingJoinsALineSplitAcrossReads() {
    var framer = framer(ProfileFraming(kind: .delimited, terminators: ["\\r\\n"]))
    #expect(framer.append(Data("A=3.0".utf8)).isEmpty)
    #expect(framer.pendingCount == 5)
    #expect(text(framer.append(Data("01!\r\nB=".utf8))) == ["A=3.001!"])
    #expect(framer.pendingCount == 2)
}

@Test func aLoneCarriageReturnDoesNotEndAMultiByteTerminator() {
    var framer = framer(ProfileFraming(kind: .delimited, terminators: ["\\r\\n"]))
    #expect(text(framer.append(Data("a\rb\r\n".utf8))) == ["a\rb"])
}

@Test func anOverlongLineIsDiscardedUpToItsTerminatorAndFramingResumes() {
    var framer = framer(ProfileFraming(kind: .delimited, terminators: ["\\n"]))
    let junk = Data(repeating: 0x41, count: ProfileFramer.maximumFrameLength * 3)
    #expect(framer.append(junk).isEmpty)
    #expect(framer.pendingCount <= ProfileFramer.maximumFrameLength)
    #expect(text(framer.append(Data("tail\nok\n".utf8))) == ["ok"])
}

@Test func fixedLengthFramingCutsEveryNBytes() {
    var framer = framer(ProfileFraming(kind: .fixedLength, length: 4))
    #expect(text(framer.append(Data("1234AB".utf8))) == ["1234"])
    #expect(text(framer.append(Data("CD5678".utf8))) == ["ABCD", "5678"])
}

@Test func startEndFramingKeepsOnlyTheBytesBetweenMarkersAndDropsNoise() {
    var framer = framer(ProfileFraming(kind: .startEnd, start: "\\x02", end: "\\x03"))
    #expect(text(framer.append(Data([0x41, 0x02, 0x31, 0x32]))).isEmpty)
    #expect(text(framer.append(Data([0x33, 0x03, 0x58, 0x02, 0x34, 0x03]))) == ["123", "4"])
}

@Test func startEndFramingAbandonsAFrameThatNeverEnds() {
    var framer = framer(ProfileFraming(kind: .startEnd, start: "<", end: ">"))
    var data = Data("<".utf8)
    data.append(Data(repeating: 0x41, count: ProfileFramer.maximumFrameLength + 10))
    #expect(framer.append(data).isEmpty)
    #expect(framer.pendingCount == 0)
    #expect(text(framer.append(Data("<ok>".utf8))) == ["ok"])
}

@Test func clearDropsABufferedPartialFrame() {
    var framer = framer(ProfileFraming(kind: .delimited, terminators: ["\\n"]))
    _ = framer.append(Data("partial".utf8))
    framer.clear()
    #expect(text(framer.append(Data("fresh\n".utf8))) == ["fresh"])
}

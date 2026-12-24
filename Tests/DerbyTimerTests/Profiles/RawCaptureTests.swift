import Foundation
import Testing

@testable import DerbyTimer

private func eventually(_ condition: () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(5)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}

@Test func captureOpensAtTheRequestedBaudAndCollectsInboundBytes() async {
    let link = FakeSerialLink()
    let capture = RawCapture(link: link)
    await capture.start(settings: SerialSettings(baudRate: 19200))
    #expect(link.opens == [SerialSettings(baudRate: 19200)])
    #expect(await eventually { await capture.state == .capturing })
    link.inject("A=3.0")
    link.inject("01!\r\n")
    #expect(await eventually { await capture.bytes == Data("A=3.001!\r\n".utf8) })
    await capture.stop()
    #expect(link.closes == 1)
    #expect(await capture.state == .stopped)
    #expect(await capture.bytes == Data("A=3.001!\r\n".utf8))
}

@Test func captureReportsAnOpenFailureAndKeepsNothing() async {
    let link = FakeSerialLink()
    link.failOpen(code: 13)
    let capture = RawCapture(link: link)
    await capture.start(settings: SerialSettings(baudRate: 9600))
    #expect(await eventually { await capture.state == .failed(code: 13) })
    #expect(await capture.bytes.isEmpty)
}

@Test func captureStopsWhenTheDeviceIsUnplugged() async {
    let link = FakeSerialLink()
    let capture = RawCapture(link: link)
    await capture.start(settings: SerialSettings(baudRate: 9600))
    #expect(await eventually { await capture.state == .capturing })
    link.inject(.removed)
    #expect(await eventually { await capture.state == .failed(code: ENODEV) })
}

@Test func captureKeepsTheFirstBytesUpToItsLimitAndSaysSo() async {
    let link = FakeSerialLink()
    let capture = RawCapture(link: link, limit: 8)
    await capture.start(settings: SerialSettings(baudRate: 9600))
    link.inject("0123456789")
    #expect(await eventually { await capture.isTruncated })
    #expect(await capture.bytes == Data("01234567".utf8))
}

@Test func clearEmptiesTheBufferWithoutClosingTheLink() async {
    let link = FakeSerialLink()
    let capture = RawCapture(link: link)
    await capture.start(settings: SerialSettings(baudRate: 9600))
    link.inject("abc")
    #expect(await eventually { await capture.bytes.count == 3 })
    await capture.clear()
    #expect(await capture.bytes.isEmpty)
    #expect(link.closes == 0)
}

@Test func captureTreatsENOTTYWhileOpeningAsAnOpenFailure() async {
    let link = FakeSerialLink()
    link.failOpen(code: ENOTTY)
    let capture = RawCapture(link: link)
    await capture.start(settings: SerialSettings(baudRate: 9600))
    #expect(await eventually { await capture.state == .failed(code: ENOTTY) })
    #expect(link.closes == 1)
}

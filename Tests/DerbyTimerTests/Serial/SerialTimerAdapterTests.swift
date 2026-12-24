import Foundation
import Testing

@testable import DerbyTimer

private struct Rig {
    let link = FakeSerialLink()
    let log = MemoryLog()
    let adapter: SerialTimerAdapter
    let reader: EventReader

    init(canForceEnd: Bool = true, baudRate: Int = 19200) {
        adapter = SerialTimerAdapter(
            link: link, parser: SyntheticLineParser(canForceEnd: canForceEnd),
            settings: SerialSettings(baudRate: baudRate),
            log: log, now: { Date(timeIntervalSince1970: 1_798_000_000.5) })
        reader = EventReader(adapter)
    }

    func connected() async throws -> Rig {
        let rig = self
        try await rig.adapter.connect()
        #expect(await rig.reader.next(1) == [.connected(model: nil)])
        return rig
    }
}

@Test func connectOpensTheLinkAtTheConfiguredBaudAndReportsConnected() async throws {
    let rig = Rig(baudRate: 57600)
    try await rig.adapter.connect()
    #expect(rig.link.opens == [SerialSettings(baudRate: 57600)])
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
}

@Test(arguments: [Int32(2), 13, 16])
func connectThrowsWhenTheOpenFails(code: Int32) async {
    let rig = Rig()
    rig.link.failOpen(code: code)
    await #expect(throws: SerialAdapterError.openFailed(code: code)) {
        try await rig.adapter.connect()
    }
    #expect(rig.link.closes == 1)
}

@Test func failedOpenLeavesTheAdapterDisconnectedAndRetryable() async throws {
    let rig = Rig()
    rig.link.failOpen(code: 2)
    try? await rig.adapter.connect()
    await #expect(throws: SerialAdapterError.notConnected) { try await rig.adapter.reset() }
    rig.link.succeedOpen()
    try await rig.adapter.connect()
    #expect(rig.link.opens.count == 2)
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
}

@Test func secondConnectWhileConnectedDoesNothing() async throws {
    let rig = try await Rig().connected()
    try await rig.adapter.connect()
    #expect(rig.link.opens.count == 1)
}

@Test func inboundBytesEmitRawThenParsedEventsAcrossChunks() async throws {
    let rig = try await Rig().connected()
    rig.link.inject("HELLO SYN-1\r\nGA")
    rig.link.inject("TE\r\n")
    #expect(
        await rig.reader.next(4) == [
            .raw(direction: .inbound, bytes: Data("HELLO SYN-1\r\nGA".utf8)),
            .connected(model: "SYN-1"),
            .raw(direction: .inbound, bytes: Data("TE\r\n".utf8)),
            .gateOpened,
        ])
}

@Test func resultsApplyTheNoTimeRule() async throws {
    let rig = try await Rig().connected()
    rig.link.inject("RESULT 1=3.001 2=0.000 3=9.999 4=P4\r\n")
    let events = await rig.reader.next(2)
    #expect(
        events.last
            == .result([
                LaneResult(lane: 1, time: 3_001_000, place: nil),
                LaneResult(lane: 2, time: nil, place: nil),
                LaneResult(lane: 3, time: nil, place: nil),
                LaneResult(lane: 4, time: nil, place: 4),
            ]))
}

@Test func resetThenArmSendTheParsersCommandsAndEmitRawOutbound() async throws {
    let rig = try await Rig().connected()
    try await rig.adapter.reset()
    try await rig.adapter.arm(lanes: [3, 1])
    #expect(rig.link.sent == [Data("RST\r\n".utf8), Data("ARM 1,3\r\n".utf8)])
    #expect(
        await rig.reader.next(2) == [
            .raw(direction: .outbound, bytes: Data("RST\r\n".utf8)),
            .raw(direction: .outbound, bytes: Data("ARM 1,3\r\n".utf8)),
        ])
}

@Test func forceEndSendsWhenSupportedAndIsANoOpWhenNot() async throws {
    let on = try await Rig(canForceEnd: true).connected()
    #expect(on.adapter.supportsForceEnd)
    try await on.adapter.forceEnd()
    #expect(on.link.sent == [Data("END\r\n".utf8)])

    let off = try await Rig(canForceEnd: false).connected()
    #expect(!off.adapter.supportsForceEnd)
    try await off.adapter.forceEnd()
    #expect(off.link.sent.isEmpty)
}

@Test func commandsBeforeConnectThrowAndSendNothing() async {
    let rig = Rig()
    await #expect(throws: SerialAdapterError.notConnected) { try await rig.adapter.reset() }
    await #expect(throws: SerialAdapterError.notConnected) { try await rig.adapter.arm(lanes: [1]) }
    await #expect(throws: SerialAdapterError.notConnected) { try await rig.adapter.forceEnd() }
    #expect(rig.link.sent.isEmpty)
}

@Test(arguments: [
    SerialLinkEvent.removed, .error(code: 5), .error(code: 6),
])
func disconnectSignalsEmitOneDisconnectedAndCloseOnce(signal: SerialLinkEvent) async throws {
    let rig = try await Rig().connected()
    rig.link.inject(signal)
    rig.link.inject(.removed)
    rig.link.inject(.error(code: 5))
    rig.link.inject(.error(code: 6))
    let first = await rig.reader.next(1)
    guard case .disconnected(let reason) = first[0] else {
        Issue.record("expected disconnected, got \(first[0])")
        return
    }
    #expect(reason != nil)
    try await rig.adapter.connect()
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
    #expect(rig.link.closes == 1)
}

@Test(arguments: [Int32(25), 22, 4, 35])
func otherErrorsAreLoggedButNeverDisconnect(code: Int32) async throws {
    let rig = try await Rig().connected()
    rig.link.inject(.error(code: code))
    rig.link.inject("GATE\r\n")
    #expect(
        await rig.reader.next(2) == [
            .raw(direction: .inbound, bytes: Data("GATE\r\n".utf8)), .gateOpened,
        ])
    #expect(rig.link.closes == 0)
}

@Test func repeatedErrorCodesAreLoggedOncePerOpen() async throws {
    let rig = try await Rig().connected()
    for _ in 0..<50 { rig.link.inject(.error(code: 25)) }
    rig.link.inject("GATE\r\n")
    _ = await rig.reader.next(2)
    let errorLines = rig.log.lines.filter { $0.contains(" evt ") && $0.contains("error") }
    #expect(errorLines.count == 1)
}

@Test func failedSendThrowsAndDisconnectsOnce() async throws {
    let rig = try await Rig().connected()
    rig.link.failSends()
    await #expect(throws: SerialAdapterError.sendFailed) { try await rig.adapter.reset() }
    await #expect(throws: SerialAdapterError.notConnected) { try await rig.adapter.reset() }
    let events = await rig.reader.next(2)
    #expect(events.first == .raw(direction: .outbound, bytes: Data("RST\r\n".utf8)))
    guard case .disconnected = events[1] else {
        Issue.record("expected disconnected, got \(events[1])")
        return
    }
    #expect(rig.link.closes == 1)
}

@Test func bytesAfterADisconnectAreIgnored() async throws {
    let rig = try await Rig().connected()
    rig.link.inject(.removed)
    rig.link.inject("GATE\r\n")
    #expect(
        await rig.reader.next(2) == [
            .disconnected(reason: "Device removed"),
            .raw(direction: .inbound, bytes: Data("GATE\r\n".utf8)),
        ])
    try await rig.adapter.connect()
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
    #expect(rig.log.lines.contains { $0.hasSuffix("rx 6B 47 41 54 45 0D 0A |GATE..|") })
}

@Test func bytesWhileConnectingAreLoggedAndEmittedRawButNotParsed() async throws {
    let rig = Rig()
    rig.link.deferOpen()
    let adapter = rig.adapter
    let connecting = Task { try await adapter.connect() }
    while rig.link.opens.isEmpty { await Task.yield() }
    rig.link.inject("GATE\r\n")
    rig.link.inject(.opened)
    try await connecting.value
    #expect(
        await rig.reader.next(2) == [
            .raw(direction: .inbound, bytes: Data("GATE\r\n".utf8)), .connected(model: nil),
        ])
    #expect(rig.log.lines.contains { $0.hasSuffix("rx 6B 47 41 54 45 0D 0A |GATE..|") })
}

@Test func connectWaitsForADelayedCloseBeforeReopening() async throws {
    let rig = try await Rig().connected()
    rig.link.holdCloses()
    await rig.adapter.disconnect()
    let adapter = rig.adapter
    let reconnecting = Task { try await adapter.connect() }
    for _ in 0..<50 { await Task.yield() }
    #expect(rig.link.opens.count == 1)
    rig.link.completeCloses()
    try await reconnecting.value
    #expect(rig.link.opens.count == 2)
    #expect(
        await rig.reader.next(2) == [.disconnected(reason: nil), .connected(model: nil)])
}

@Test func eventsQueuedBeforeADelayedCloseCompletesNeverAffectTheNextSession() async throws {
    let rig = try await Rig().connected()
    rig.link.holdCloses()
    rig.link.inject(.removed)
    #expect(await rig.reader.next(1) == [.disconnected(reason: "Device removed")])
    rig.link.inject(.error(code: 5))
    rig.link.inject(.removed)
    let adapter = rig.adapter
    let reconnecting = Task { try await adapter.connect() }
    for _ in 0..<50 { await Task.yield() }
    rig.link.completeCloses()
    try await reconnecting.value
    rig.link.inject("GATE\r\n")
    #expect(
        await rig.reader.next(3) == [
            .connected(model: nil),
            .raw(direction: .inbound, bytes: Data("GATE\r\n".utf8)), .gateOpened,
        ])
}

@Test func disconnectThenImmediateReconnectOpensTwiceInOrder() async throws {
    let rig = try await Rig().connected()
    await rig.adapter.disconnect()
    try await rig.adapter.connect()
    #expect(rig.link.opens.count == 2)
    #expect(
        await rig.reader.next(2) == [.disconnected(reason: nil), .connected(model: nil)])
}

@Test func reconnectingDropsAPartialLineFromTheOldSession() async throws {
    let rig = try await Rig().connected()
    rig.link.inject("GA")
    rig.link.inject(.removed)
    _ = await rig.reader.next(2)
    try await rig.adapter.connect()
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
    rig.link.inject("TE\r\nGATE\r\n")
    let events = await rig.reader.next(2)
    #expect(events.filter { $0 == .gateOpened }.count == 1)
    #expect(rig.link.opens.count == 2)
}

@Test func explicitDisconnectClosesAndReportsWithoutAReason() async throws {
    let rig = try await Rig().connected()
    await rig.adapter.disconnect()
    #expect(await rig.reader.next(1) == [.disconnected(reason: nil)])
    #expect(rig.link.closes == 1)
    await rig.adapter.disconnect()
    #expect(rig.link.closes == 1)
    try await rig.adapter.connect()
    #expect(await rig.reader.next(1) == [.connected(model: nil)])
    #expect(rig.link.closes == 1)
}

@Test func everyByteInBothDirectionsAndLifecycleEventsAreLogged() async throws {
    let rig = try await Rig().connected()
    rig.link.inject("GATE\r\n")
    try await rig.adapter.reset()
    _ = await rig.reader.next(2)
    let stamp = "2026-12-23T04:26:40.500Z"
    #expect(rig.log.lines.contains("\(stamp) evt opened"))
    #expect(rig.log.lines.contains("\(stamp) rx 6B 47 41 54 45 0D 0A |GATE..|"))
    #expect(rig.log.lines.contains("\(stamp) tx 5B 52 53 54 0D 0A |RST..|"))
}

@Test func linkErrorClassification() {
    #expect(SerialLinkEvent.error(code: 5).isDisconnect)
    #expect(SerialLinkEvent.error(code: 6).isDisconnect)
    #expect(SerialLinkEvent.removed.isDisconnect)
    #expect(!SerialLinkEvent.error(code: 25).isDisconnect)
    #expect(!SerialLinkEvent.opened.isDisconnect)
}

@Test func failedCloseSurfacesAsATypedErrorOnTheNextConnect() async throws {
    let rig = try await Rig().connected()
    rig.link.holdCloses()
    rig.link.inject(.removed)
    #expect(await rig.reader.next(1) == [.disconnected(reason: "Device removed")])
    rig.link.completeCloses(failingWith: 5)
    await #expect(throws: SerialAdapterError.closeFailed(code: 5)) {
        try await rig.adapter.connect()
    }
    await #expect(throws: SerialAdapterError.closeFailed(code: 5)) {
        try await rig.adapter.connect()
    }
    #expect(rig.link.opens.count == 1)
}

@Test func connectWaitingOnACloseThatFailsThrowsInsteadOfHanging() async throws {
    let rig = try await Rig().connected()
    rig.link.holdCloses()
    await rig.adapter.disconnect()
    let adapter = rig.adapter
    let reconnecting = Task { try await adapter.connect() }
    for _ in 0..<50 { await Task.yield() }
    rig.link.completeCloses(failingWith: 16)
    await #expect(throws: SerialAdapterError.closeFailed(code: 16)) {
        try await reconnecting.value
    }
    #expect(rig.link.opens.count == 1)
}

@Test func anOpenThatReportsENOTTYFailsInsteadOfWaitingForever() async throws {
    let rig = Rig()
    rig.link.failOpen(code: ENOTTY)
    let attempt = Task { try await rig.adapter.connect() }
    defer { attempt.cancel() }
    try #require(await eventually { rig.link.closes == 1 })
    await #expect(throws: SerialAdapterError.openFailed(code: ENOTTY)) { try await attempt.value }
}

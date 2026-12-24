import Foundation
import Testing

@testable import DerbyTimer

@Test func aProfileAdapterOpensWithTheProfileSerialSettingsAndSpeaksItsCommands() async throws {
    var profile = BuiltInTimerProfiles.champSmartLine
    profile.serial = SerialSettings(baudRate: 38400, dataBits: 7, parity: .even, stopBits: 2)
    let link = FakeSerialLink()
    let adapter = try SerialTimerAdapter(link: link, profile: profile)
    let reader = EventReader(adapter)
    try await adapter.connect()
    #expect(link.opens == [SerialSettings(baudRate: 38400, dataBits: 7, parity: .even, stopBits: 2)])
    #expect(await reader.next(1) == [.connected(model: nil)])
    try await adapter.reset()
    try await adapter.arm(lanes: [1, 2])
    try await adapter.forceEnd()
    #expect(
        link.sent.map { String(decoding: $0, as: UTF8.self) }
            == ["r\r", "om0\rom3\rom4\rom5\rom6\rom7\rom8\rrg\r", "ra\r"])
    #expect(adapter.supportsForceEnd)
}

@Test func resultBytesBecomeResultEventsAfterTheRawBytes() async throws {
    let link = FakeSerialLink()
    let adapter = try SerialTimerAdapter(link: link, profile: BuiltInTimerProfiles.fastTrack)
    let reader = EventReader(adapter)
    try await adapter.connect()
    _ = await reader.next(1)
    let wire = Data("A=3.001! B=3.002\" C=0.000\r\n".utf8)
    link.inject(.received(wire))
    #expect(
        await reader.next(2) == [
            .raw(direction: .inbound, bytes: wire),
            .result([
                LaneResult(lane: 1, time: 3_001_000, place: 1),
                LaneResult(lane: 2, time: 3_002_000, place: 2),
                LaneResult(lane: 3, time: nil, place: nil),
            ]),
        ])
}

@Test func theConnectCommandGoesOutOnceTheLinkOpensAndIsLogged() async throws {
    var profile = BuiltInTimerProfiles.dtx000
    profile.commands.connect = "V\\r"
    profile.rules.insert(LineRule(kind: .model, lead: "VER "), at: 0)
    let link = FakeSerialLink()
    let log = MemoryLog()
    let adapter = try SerialTimerAdapter(link: link, profile: profile, log: log)
    let reader = EventReader(adapter)
    try await adapter.connect()
    #expect(link.sent == [Data("V\r".utf8)])
    #expect(await reader.next(2) == [.connected(model: nil), .raw(direction: .outbound, bytes: Data("V\r".utf8))])
    link.inject("VER Rig 2\r\n")
    #expect(await reader.next(2).last == .connected(model: "Rig 2"))
    #expect(log.lines.contains { $0.contains(" tx 2B 56 0D |V.|") })
}

@Test func aProfileWithoutAForceEndCommandSaysSo() throws {
    var profile = BuiltInTimerProfiles.dtx000
    profile.commands.forceEnd = nil
    let adapter = try SerialTimerAdapter(link: FakeSerialLink(), profile: profile)
    #expect(!adapter.supportsForceEnd)
}

@Test func anInvalidProfileCannotBuildAnAdapter() {
    var profile = BuiltInTimerProfiles.dtx000
    profile.serial.baudRate = 1
    #expect(throws: ProfileValidationError.self) {
        try SerialTimerAdapter(link: FakeSerialLink(), profile: profile)
    }
}

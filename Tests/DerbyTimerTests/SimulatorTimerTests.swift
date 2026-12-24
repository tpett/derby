import Foundation
import Testing

@testable import DerbyTimer

private func drain(_ sim: SimulatorTimer) async -> [TimerEvent] {
    await sim.finishEvents()
    var out: [TimerEvent] = []
    for await event in sim.events { out.append(event) }
    return out
}

private func results(_ events: [TimerEvent]) -> [[LaneResult]] {
    events.compactMap { if case .result(let r) = $0 { r } else { nil } }
}

private func armedSim(
    seed: UInt64 = 42, faults: Set<SimulatorFault> = [], lanes: Set<Int> = [1, 2, 3, 4],
    supportsForceEnd: Bool = true
) async throws -> SimulatorTimer {
    let sim = SimulatorTimer(
        configuration: .init(seed: seed, faults: faults, supportsForceEnd: supportsForceEnd))
    try await sim.connect()
    try await sim.reset()
    try await sim.arm(lanes: lanes)
    return sim
}

@Test func connectReportsModel() async throws {
    let sim = SimulatorTimer()
    try await sim.connect()
    #expect(await drain(sim) == [.connected(model: "Simulator")])
}

private struct EmissionCase: Sendable {
    var faults: Set<SimulatorFault>
    var expected: Int
}

@Test(arguments: [
    EmissionCase(faults: [], expected: 3),
    EmissionCase(faults: [.duplicateResult], expected: 4),
    EmissionCase(faults: [.noGateEvent], expected: 2),
    EmissionCase(faults: [.noResult], expected: 2),
    EmissionCase(faults: [.earlyResult], expected: 4),
])
private func eventsEmittedCountsEveryYieldedEvent(_ emission: EmissionCase) async throws {
    let sim = try await armedSim(faults: emission.faults)
    try await sim.runHeat()
    #expect(await sim.eventsEmitted == emission.expected)
    #expect(await drain(sim).count == emission.expected)
}

@Test func timesAreNearThreeSecondsInMicroseconds() async throws {
    let sim = try await armedSim()
    try await sim.runHeat()
    let r = try #require(results(await drain(sim)).first)
    #expect(r.map(\.lane) == [1, 2, 3, 4])
    for lane in r {
        let t = try #require(lane.time)
        #expect((2_500_000...3_500_000).contains(t))
    }
}

@Test func placesFollowTimes() async throws {
    let sim = try await armedSim()
    try await sim.runHeat()
    let r = try #require(results(await drain(sim)).first)
    let byPlace = r.sorted { $0.place! < $1.place! }
    #expect(byPlace.map(\.place) == [1, 2, 3, 4])
    #expect(byPlace.map(\.time!) == byPlace.map(\.time!).sorted())
}

@Test func sameSeedGivesSameTimesAndDifferentSeedDiffers() async throws {
    let a = try await armedSim(seed: 7)
    let b = try await armedSim(seed: 7)
    let c = try await armedSim(seed: 8)
    try await a.runHeat()
    try await b.runHeat()
    try await c.runHeat()
    let ra = results(await drain(a))
    #expect(ra == results(await drain(b)))
    #expect(ra != results(await drain(c)))
}

@Test func gateOpenedPrecedesResult() async throws {
    let sim = try await armedSim()
    try await sim.runHeat()
    let events = await drain(sim)
    #expect(events.dropFirst().first == .gateOpened)
    #expect(results(events).count == 1)
}

@Test func onlyArmedLanesRun() async throws {
    let sim = try await armedSim(lanes: [2, 4])
    try await sim.runHeat()
    let r = try #require(results(await drain(sim)).first)
    #expect(r.map(\.lane) == [2, 4])
}

@Test func missingLaneArrivesBlank() async throws {
    let sim = try await armedSim(faults: [.missingLane(3)])
    try await sim.runHeat()
    let r = try #require(results(await drain(sim)).first)
    let blank = try #require(r.first { $0.lane == 3 })
    #expect(blank.time == nil && blank.place == nil)
    #expect(r.filter { $0.lane != 3 }.compactMap(\.place).sorted() == [1, 2, 3])
}

@Test func noResultEmitsGateButNoResult() async throws {
    let sim = try await armedSim(faults: [.noResult])
    try await sim.runHeat()
    let events = await drain(sim)
    #expect(events.contains(.gateOpened))
    #expect(results(events).isEmpty)
}

@Test func duplicateResultIsResentIdentically() async throws {
    let sim = try await armedSim(faults: [.duplicateResult])
    try await sim.runHeat()
    let r = results(await drain(sim))
    #expect(r.count == 2)
    #expect(r[0] == r[1])
}

@Test func earlyResultArrivesBeforeArming() async throws {
    let sim = SimulatorTimer(configuration: .init(seed: 1, faults: [.earlyResult]))
    try await sim.connect()
    try await sim.reset()
    try await sim.arm(lanes: [1, 2, 3, 4])
    try await sim.runHeat()
    let events = await drain(sim)
    let early = try #require(events.firstIndex { if case .result = $0 { true } else { false } })
    let gate = try #require(events.firstIndex(of: .gateOpened))
    #expect(early < gate)
    #expect(results(events).count == 2)
}

@Test func noGateEventStillReportsResult() async throws {
    let sim = try await armedSim(faults: [.noGateEvent])
    try await sim.runHeat()
    let events = await drain(sim)
    #expect(!events.contains(.gateOpened))
    #expect(results(events).count == 1)
}

@Test func disconnectDuringRaceDropsResult() async throws {
    let sim = try await armedSim(faults: [.disconnect])
    try await sim.runHeat()
    let events = await drain(sim)
    #expect(events.last == .disconnected(reason: "Simulated disconnect"))
    #expect(results(events).isEmpty)
    await #expect(throws: SimulatorError.notConnected) { try await sim.reset() }
}

@Test func reconnectAfterDisconnectWorks() async throws {
    let sim = try await armedSim(faults: [.disconnect])
    try await sim.runHeat()
    try await sim.connect()
    try await sim.reset()
    try await sim.arm(lanes: [1])
    #expect(sim.supportsForceEnd)
}

@Test func armWithoutConnectThrows() async {
    let sim = SimulatorTimer()
    await #expect(throws: SimulatorError.notConnected) { try await sim.arm(lanes: [1]) }
}

@Test func openGateWithoutArmThrows() async throws {
    let sim = SimulatorTimer()
    try await sim.connect()
    await #expect(throws: SimulatorError.notArmed) { try await sim.runHeat() }
}

@Test func forceEndFinishesRunningHeatWhenSupported() async throws {
    let sim = try await armedSim()
    try await sim.openGate()
    try await sim.forceEnd()
    #expect(results(await drain(sim)).count == 1)
}

@Test func forceEndIsNoOpWhenUnsupported() async throws {
    let sim = try await armedSim(supportsForceEnd: false)
    #expect(sim.supportsForceEnd == false)
    try await sim.openGate()
    try await sim.forceEnd()
    #expect(results(await drain(sim)).isEmpty)
}

@Test func resetDisarms() async throws {
    let sim = try await armedSim()
    try await sim.reset()
    await #expect(throws: SimulatorError.notArmed) { try await sim.runHeat() }
}

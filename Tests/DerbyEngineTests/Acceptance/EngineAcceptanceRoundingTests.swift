import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineAcceptanceRounding")
struct EngineAcceptanceRoundingTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var dropSlowest: Bool
        var offsets: [Int]
        var testDescription: String { "drop slowest \(dropSlowest)" }
    }

    nonisolated static let cases = [
        Case(dropSlowest: true, offsets: [149, 150, 151, 450]),
        Case(dropSlowest: false, offsets: [199, 200, 201, 600]),
    ]

    @Test(arguments: cases)
    func averagesRoundHalfUpAtTheMidpointAndUnequalRawAveragesCanTie(spec: Case) async throws {
        var config = AcceptanceConfig(mode: .typed, grouping: .separate, laneCount: 4)
        config.dropSlowest = spec.dropSlowest
        let event = try await AcceptanceEvent.create(config)
        do { try await body(event, spec) } catch {
            await event.cleanUp()
            throw error
        }
        await event.cleanUp()
    }

    private func body(_ event: AcceptanceEvent, _ spec: Case) async throws {
        var cars: [EntryID] = []
        for n in 1...4 { cars.append(try event.checkIn("R\(n)", level: 1, number: n)) }
        try event.engine.buildSchedule(seed: 5)

        let offset = Dictionary(uniqueKeysWithValues: zip(cars, spec.offsets))
        let slow = spec.dropSlowest ? 9_000_000 : 3_000_000
        while let next = event.nextQueued() {
            try await event.race(next.id) { car in
                switch car.lane {
                case 1: 3_000_000 + offset[car.entry]!
                case 4: slow
                default: 3_000_000
                }
            }
        }
        try event.verify("rounding")

        let raw = try event.loadRaw()
        let standings = Ranking.standings(
            group: .level(LevelID(1)), entries: raw.entries, runs: raw.runs, heats: raw.heats,
            settings: raw.settings)
        let rows = standings.rows.map { ($0.entry, $0.place, OracleState($0.score.state)) }
        #expect(rows.map(\.0) == cars)
        #expect(rows.map(\.1) == [1, 2, 2, 4])
        #expect(rows.map(\.2) == [30_000, 30_001, 30_001, 30_002].map { .complete($0) })
        #expect(standings.awardTies == [Tie(place: 2, entries: [cars[1], cars[2]])])
    }
}

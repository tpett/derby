import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineAcceptanceEvent")
struct EngineAcceptanceEventTests {
    nonisolated static let configurations: [AcceptanceConfig] = [
        AcceptanceConfig(mode: .simulator, grouping: .separate, laneCount: 4),
        AcceptanceConfig(mode: .simulator, grouping: .mixed, laneCount: 4),
        AcceptanceConfig(mode: .typed, grouping: .separate, laneCount: 4),
        AcceptanceConfig(mode: .typed, grouping: .mixed, laneCount: 4),
        AcceptanceConfig(mode: .typed, grouping: .mixed, laneCount: 3),
        AcceptanceConfig(mode: .simulator, grouping: .separate, laneCount: 2),
        AcceptanceConfig(mode: .typed, grouping: .mixed, laneCount: 4, dropSlowest: false),
        AcceptanceConfig(mode: .simulator, grouping: .separate, laneCount: 3, dropSlowest: false),
    ]

    @Test(arguments: configurations)
    func aWholeEventRunsFromCheckInToExport(config: AcceptanceConfig) async throws {
        let event = try await AcceptanceEvent.create(config)
        do {
            try await event.runWholeEvent()
        } catch {
            await event.cleanUp()
            throw error
        }
        await event.cleanUp()
    }
}

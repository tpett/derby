import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

/// Loose CI-safe ceilings; the measured latencies are printed on every run.
private let commandBudget = Duration.seconds(1)
private let buildBudget = Duration.seconds(5)

@MainActor
@Suite("EngineAcceptanceSpeed")
struct EngineAcceptanceSpeedTests {
    private func measure(_ label: String, _ body: () async throws -> Void) async rethrows -> Duration {
        let start = ContinuousClock.now
        try await body()
        let elapsed = ContinuousClock.now - start
        print("EngineAcceptanceSpeed \(label): \(elapsed)")
        return elapsed
    }

    private func seeded(_ h: EngineHarness) throws -> ScaledEvent {
        try h.seedScaledEvent(official: 80, open: 20, totalHeats: 400, racedScheduled: 60)
    }

    @Test func theScaledEventHasHundredEntriesAndFourHundredHeats() async throws {
        try await withEngine { h in
            let event = try seeded(h)
            #expect(h.engine.snapshot.roster.count == 100)
            #expect(event.totalHeats == 400)
            #expect(event.scheduledHeats > 60)
        }
    }

    @Test func buildingTheScheduleStaysUnderBudget() async throws {
        try await withEngine { h in
            try h.store.perform("seed", at: at(1)) { tx in
                for index in 0..<100 {
                    var entry = EntryRecord(
                        racerName: "R\(index)", carName: "C\(index)", carNumber: index + 1,
                        levelID: LevelID(Int64(index % 4 + 1)), class: .official, bodyType: .wood,
                        checkedIn: true, weight: Weight(hundredths: 450), inspection: .passed)
                    try tx.insert(&entry)
                }
            }
            try h.engine.reload()
            let elapsed = try await measure("build-schedule") { try h.engine.buildSchedule(seed: 1) }
            #expect(elapsed < buildBudget)
        }
    }

    @Test func stageAcceptEditAndCheckInEachStayUnderBudgetAtFullScale() async throws {
        try await withEngine { h in
            let event = try seeded(h)
            var elapsed: [Duration] = []

            elapsed.append(try await measure("reload") { try h.engine.reload() })
            elapsed.append(
                try await measure("stage") {
                    try await h.engine.stageHeat(event.firstQueued)
                })
            elapsed.append(
                try await measure("accept-typed") {
                    try h.engine.accept(heat: event.firstQueued, typed: fourTyped)
                })
            let racedHeat = try #require(
                h.engine.snapshot.schedule.heats.first { $0.status == .done && $0.counts }
            ).id
            elapsed.append(
                try await measure("edit-run") {
                    try h.engine.editRun(heat: racedHeat, lane: 1, time: "3.001", outcome: .finished)
                })
            let car = try #require(h.engine.snapshot.roster.first)
            elapsed.append(
                try await measure("save-check-in") {
                    try h.engine.saveCheckIn(
                        car.id,
                        CheckInSave(
                            details: EntryDetails(
                                racerName: "Renamed", carName: car.carName, levelID: car.levelID,
                                class: car.class, bodyType: car.bodyType),
                            carNumber: car.carNumber, weight: Weight(hundredths: 449),
                            inspection: .passed))
                })
            for time in elapsed { #expect(time < commandBudget) }
        }
    }
}

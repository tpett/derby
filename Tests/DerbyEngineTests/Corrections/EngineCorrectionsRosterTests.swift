import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsRoster")
struct EngineCorrectionsRosterTests {
    @Test func withdrawingAndRemovingKeepTheHeatLanesAndRuns() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let lanes = try h.laneRow(heat.id)
            let runs = try h.runs(heat)
            try h.engine.withdraw(EntryID(heat.entries[1]!))
            try h.engine.remove(EntryID(heat.entries[2]!), reason: nil)
            #expect(try h.laneRow(heat.id) == lanes)
            #expect(try h.runs(heat) == runs)
            #expect(try h.store.occupiedHeatLanes(heat: Int64(heat.id)).map(\.lane) == [3, 4])
        }
    }

    @Test func reinstatingRefillsTheLanesOfTheCarsQueuedHeats() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            let car = cars[0]
            try h.engine.withdraw(car)
            let outcome = try h.engine.reinstate(car)
            let expected = heats.flatMap { heat in
                heat.lanes.indices.filter { heat.lanes[$0] == car.rawValue }.map {
                    [Int(heat.id), $0 + 1]
                }
            }
            #expect(outcome.refilledLanes.map { [$0.heatID, $0.lane] } == expected)
            #expect(outcome.makeUpHeats.isEmpty)
            #expect(try h.storedHeats() == heats)
        }
    }

    @Test func reinstatingCanMakeUpTheLanesItMissedWhileOut() async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            let car = try #require(heats[0].lanes.compactMap { $0 }.first.map(EntryID.init))
            try h.engine.withdraw(car)
            for heat in heats.prefix(2) { try h.acceptPresent(heat.id) }
            let missed = heats.prefix(2).flatMap { heat in
                heat.lanes.indices.filter { heat.lanes[$0] == car.rawValue }.map { $0 + 1 }
            }
            #expect(!missed.isEmpty)
            let preview = try h.engine.previewReinstate(car)
            #expect(preview.makeUps.count == missed.count)
            let before = try h.storedHeats().count
            let outcome = try h.engine.reinstate(car, scheduleMakeUps: true)
            #expect(outcome.makeUpHeats.count == missed.count)
            let made = try h.storedHeats().suffix(missed.count)
            #expect(try h.storedHeats().count == before + missed.count)
            let lanes = made.compactMap { heat in heat.lanes.firstIndex(of: car.rawValue).map { $0 + 1 } }
            #expect(lanes == missed)
            #expect(made.allSatisfy { $0.kind == .oneOff && $0.counts })
            #expect(try h.entryRecord(car.rawValue).withdrawnAt == nil)
            #expect(try h.engine.reinstate(car, scheduleMakeUps: true).makeUpHeats.isEmpty)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func theConfirmedMakeUpsAreThePlansOwnWhileAnInPlayHeatKeepsTheCar(status: HeatStatus)
        async throws
    {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            let car = try #require(heats[0].lanes.compactMap { $0 }.first.map(EntryID.init))
            let lane = try #require(heats[0].lanes.firstIndex(of: car.rawValue)) + 1
            try h.engine.withdraw(car)
            try h.setHeatStatus(heats[0].id, status)
            let preview = try h.engine.previewReinstate(car)
            #expect(preview.makeUps.count == 1)
            let outcome = try h.engine.reinstate(car, scheduleMakeUps: true)
            #expect(outcome.makeUpHeats.count == 1)
            let made = try #require(try h.storedHeats().last)
            #expect(made.lanes.firstIndex(of: car.rawValue) == lane - 1)
            #expect(preview.makeUps.map(\.lanes) == [made.lanes.map { $0.map(EntryID.init) }])
        }
    }

    @Test func previewingWritesNothing() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            try h.engine.withdraw(cars[0])
            let audit = try h.auditRows().count
            _ = try h.engine.previewReinstate(cars[0])
            #expect(try h.auditRows().count == audit)
            #expect(try h.entryRecord(cars[0].rawValue).withdrawnAt != nil)
        }
    }

    @Test func reinstatingAndMakingUpAreOneAuditedTransaction() async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            let car = try #require(heats[0].lanes.compactMap { $0 }.first.map(EntryID.init))
            try h.engine.withdraw(car)
            try h.acceptPresent(heats[0].id)
            let start = try h.auditRows().count
            try h.engine.reinstate(car, scheduleMakeUps: true)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["reinstate-entry"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.contains { $0.entity == "entry" && $0.field == "withdrawn_at" })
            #expect(rows.contains { $0.entity == "heat" })
        }
    }

    @Test func aCarThatCannotBeScheduledKeepsItsWithdrawalWhenMakeUpsWereAsked() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let absent = try h.addReadyCar(number: 70)
            try h.engine.setCheckedIn(absent, false)
            try h.engine.withdraw(absent)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.entryNotSchedulable(absent)) {
                try h.engine.reinstate(absent, scheduleMakeUps: true)
            }
            #expect(try h.entryRecord(absent.rawValue).withdrawnAt != nil)
            #expect(try h.auditRows().count == audit)
            try h.engine.reinstate(absent)
            #expect(try h.entryRecord(absent.rawValue).withdrawnAt == nil)
        }
    }

    @Test func makeUpsWithNoScheduleAreRefusedAndNothingIsWritten() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: 1)
            try h.engine.withdraw(car)
            #expect(throws: EngineError.scheduleNotBuilt) {
                try h.engine.reinstate(car, scheduleMakeUps: true)
            }
            #expect(try h.entryRecord(car.rawValue).withdrawnAt != nil)
        }
    }

    @Test func aRemovedCarCannotBeReinstated() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: 1)
            try h.engine.remove(car, reason: nil)
            #expect(throws: EngineError.entryRemoved(car)) { try h.engine.previewReinstate(car) }
            #expect(throws: EngineError.entryRemoved(car)) { try h.engine.reinstate(car) }
        }
    }
}

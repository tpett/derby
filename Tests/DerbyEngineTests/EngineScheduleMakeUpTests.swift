import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineScheduleMakeUpTests {
    @Test func aLateArrivalGetsOneCountingHeatPerLane() async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            try h.acceptHeat(try h.storedHeats()[0].id)
            let late = try h.addReadyCar(number: 50)
            let before = try h.storedHeats()
            let created = try h.engine.scheduleMakeUps(for: late)
            let heats = try h.storedHeats()
            #expect(created.count == 4)
            #expect(Array(heats.prefix(before.count)) == before)
            let made = Array(heats.suffix(4))
            #expect(made.map { Int($0.id) } == created)
            #expect(made.map(\.sequence) == Array(6...9))
            #expect(made.allSatisfy { $0.kind == .oneOff && $0.counts && $0.status == .queued })
            #expect(made.allSatisfy { $0.group == "official" })
            #expect(
                made.map(\.lanes)
                    == (0..<4).map { lane in
                        (0..<4).map { $0 == lane ? late.rawValue : nil }
                    })
        }
    }

    @Test func onlyTheLanesWithoutACountingRunAreMadeUp() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            for heat in heats.prefix(2) { try h.acceptHeat(heat.id) }
            for heat in heats.dropFirst(2) { try h.skipHeatForTest(heat.id) }
            let car = cars[0]
            let covered = Set(
                heats.prefix(2).compactMap { $0.lanes.firstIndex(of: car.rawValue).map { $0 + 1 } })
            let created = try h.engine.scheduleMakeUps(for: car)
            #expect(created.count == 4 - covered.count)
            let made = try h.storedHeats().filter { created.contains(Int($0.id)) }
            let lanes = made.compactMap { $0.lanes.firstIndex(of: car.rawValue).map { $0 + 1 } }
            #expect(Set(lanes).isDisjoint(with: covered))
            #expect(Set(lanes).union(covered) == [1, 2, 3, 4])
        }
    }

    @Test func askingAgainMakesNothingMore() async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let late = try h.addReadyCar(number: 50)
            #expect(try h.engine.scheduleMakeUps(for: late).count == 4)
            let audit = try h.auditRows().count
            #expect(try h.engine.scheduleMakeUps(for: late).isEmpty)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aCarAlreadyInTheScheduleNeedsNone() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            #expect(try h.engine.scheduleMakeUps(for: cars[0]).isEmpty)
        }
    }

    @Test(arguments: 2...4) func everyLaneCountMakesOneHeatPerLane(laneCount: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = laneCount }
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let late = try h.addReadyCar(number: 50)
            #expect(try h.engine.scheduleMakeUps(for: late).count == laneCount)
        }
    }

    @Test func theMakeUpHeatsUseTheCarsGroup() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.grouping = .separate }
            try h.addReadyCars(4, level: 1)
            try h.addReadyCars(1, class: .open)
            try h.engine.buildSchedule(seed: 1)
            let lateOfficial = try h.addReadyCar(number: 60, level: 2)
            let lateOpen = try h.addReadyCar(number: 61, class: .open)
            let official = try h.engine.scheduleMakeUps(for: lateOfficial)
            let open = try h.engine.scheduleMakeUps(for: lateOpen)
            let heats = try h.storedHeats()
            #expect(Set(heats.filter { official.contains(Int($0.id)) }.map(\.group)) == ["level-2"])
            #expect(Set(heats.filter { open.contains(Int($0.id)) }.map(\.group)) == ["open"])
        }
    }

    @Test func anUnnumberedLateCarGetsMakeUps() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let late = try h.addReadyCar(number: nil)
            #expect(try h.engine.scheduleMakeUps(for: late).count == 4)
        }
    }

    @Test func aCarThatIsNotSchedulableGetsNone() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let absent = try h.addReadyCar(number: 70)
            try h.engine.setCheckedIn(absent, false)
            let withdrawn = try h.addReadyCar(number: 71)
            try h.engine.withdraw(withdrawn)
            let open = try h.addReadyCar(number: 72, class: .open)
            try h.engine.updateSettings { $0.openClassEnabled = false }
            let heats = try h.storedHeats()
            for car in [absent, withdrawn, open] {
                #expect(throws: EngineError.entryNotSchedulable(car)) {
                    try h.engine.scheduleMakeUps(for: car)
                }
            }
            #expect(try h.storedHeats() == heats)
        }
    }

    @Test func aRemovedOrUnknownCarIsRefused() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let removed = try h.addReadyCar(number: 70)
            try h.engine.remove(removed, reason: nil)
            #expect(throws: EngineError.entryRemoved(removed)) { try h.engine.scheduleMakeUps(for: removed) }
            #expect(throws: EngineError.entryNotFound(EntryID(999))) {
                try h.engine.scheduleMakeUps(for: EntryID(999))
            }
        }
    }

    @Test func makeUpsNeedABuiltSchedule() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: 1)
            #expect(throws: EngineError.scheduleNotBuilt) { try h.engine.scheduleMakeUps(for: car) }
        }
    }

    @Test func makeUpsAreOneAuditedTransaction() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let late = try h.addReadyCar(number: 50)
            let before = try h.auditRows().count
            try h.engine.scheduleMakeUps(for: late)
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["schedule-make-ups"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "heat" }.count == 4)
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 4)
        }
    }
}

extension EngineHarness {
    fileprivate func skipHeatForTest(_ id: Int64) throws { try setHeatStatus(id, .voided) }
}

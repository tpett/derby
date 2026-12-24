import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineScheduleOneOffTests {
    @Test func aOneOffHeatDoesNotCountByDefault() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(3)
            let id = try h.engine.addOneOffHeat(lanes: [cars[0], nil, cars[1], nil])
            let heat = try #require(try h.storedHeats().first)
            #expect(Int64(id) == heat.id)
            #expect(heat.kind == .oneOff && !heat.counts && heat.status == .queued)
            #expect(heat.lanes == [cars[0].rawValue, nil, cars[1].rawValue, nil])
        }
    }

    @Test func aOneOffHeatCanCount() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(1)
            try h.engine.addOneOffHeat(lanes: [nil, cars[0], nil, nil], counts: true)
            #expect(try h.storedHeats().first?.counts == true)
        }
    }

    @Test func aOneOffHeatGoesInAsTheNextHeat() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let built = try h.storedHeats()
            try h.acceptHeat(built[0].id)
            try h.acceptHeat(built[1].id)
            let id = try h.engine.addOneOffHeat(lanes: [cars[0], nil, nil, nil])
            let heats = try h.storedHeats()
            #expect(heats.map(\.id) == [built[0].id, built[1].id, Int64(id)] + built[2...].map(\.id))
            #expect(heats.map(\.sequence) == Array(1...6))
            #expect(heats.first { $0.id == Int64(id) }?.status == .queued)
        }
    }

    @Test func aOneOffHeatWithNothingQueuedGoesLast() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            for heat in try h.storedHeats() { try h.acceptHeat(heat.id) }
            let id = try h.engine.addOneOffHeat(lanes: [cars[0], nil, nil, nil])
            #expect(try h.storedHeats().last?.id == Int64(id))
            #expect(try h.storedHeats().last?.sequence == 6)
        }
    }

    @Test func aOneOffHeatTakesTheGroupOfItsFirstCar() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.grouping = .separate }
            let official = try h.addReadyCar(number: 1, level: 2)
            let open = try h.addReadyCar(number: 2, class: .open)
            try h.engine.addOneOffHeat(lanes: [nil, official, open, nil])
            try h.engine.addOneOffHeat(lanes: [open, official, nil, nil])
            #expect(Set(try h.storedHeats().map(\.group)) == ["level-2", "open"])
        }
    }

    @Test func aOneOffHeatMayUseAnUnnumberedCar() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: nil)
            try h.engine.addOneOffHeat(lanes: [car, nil, nil, nil])
            #expect(try h.storedHeats().first?.lanes.first == car.rawValue)
        }
    }

    @Test(arguments: 2...4) func aOneOffHeatMatchesTheLaneCount(laneCount: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = laneCount }
            let car = try h.addReadyCar(number: 1)
            let good = [EntryID?](repeating: nil, count: laneCount - 1) + [car]
            try h.engine.addOneOffHeat(lanes: good)
            for wrong in [laneCount - 1, laneCount + 1] {
                let lanes = [EntryID?](repeating: car, count: 1) + [EntryID?](repeating: nil, count: wrong - 1)
                #expect(throws: EngineError.wrongLaneCount(expected: laneCount, got: wrong)) {
                    try h.engine.addOneOffHeat(lanes: lanes)
                }
            }
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test func aOneOffHeatNeedsACar() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.emptyHeat) {
                try h.engine.addOneOffHeat(lanes: [nil, nil, nil, nil])
            }
        }
    }

    @Test func aCarCannotRaceTwiceInOneHeat() async throws {
        try await withEngine { h in
            let car = try h.addReadyCar(number: 1)
            #expect(throws: EngineError.duplicateCarInHeat(car)) {
                try h.engine.addOneOffHeat(lanes: [car, car, nil, nil])
            }
            #expect(try h.rowCount("heat") == 0)
        }
    }

    @Test func anUnknownRemovedOrWithdrawnCarIsRefused() async throws {
        try await withEngine { h in
            let removed = try h.addReadyCar(number: 1)
            let withdrawn = try h.addReadyCar(number: 2)
            let fine = try h.addReadyCar(number: 3)
            try h.engine.remove(removed, reason: nil)
            try h.engine.withdraw(withdrawn)
            #expect(throws: EngineError.entryNotFound(EntryID(999))) {
                try h.engine.addOneOffHeat(lanes: [fine, EntryID(999), nil, nil])
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.addOneOffHeat(lanes: [fine, removed, nil, nil])
            }
            #expect(throws: EngineError.entryWithdrawn(withdrawn)) {
                try h.engine.addOneOffHeat(lanes: [fine, withdrawn, nil, nil])
            }
            #expect(try h.rowCount("heat") == 0)
        }
    }

    @Test func aOneOffHeatIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let before = try h.auditRows().count
            try h.engine.addOneOffHeat(lanes: [cars[0], cars[1], nil, nil])
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["add-one-off-heat"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "heat" && $0.field == nil }.count == 1)
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 2)
            #expect(rows.filter { $0.field == "sequence" }.count == 5)
        }
    }
}

@MainActor
struct EngineScheduleSkipTests {
    @Test(arguments: [true, false]) func skippingOrDeletingAQueuedHeatVoidsIt(skip: Bool) async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let target = try h.storedHeats()[1]
            if skip {
                try h.engine.skipHeat(Int(target.id))
            } else {
                try h.engine.deleteHeat(Int(target.id))
            }
            let after = try h.storedHeats()
            let voided = try #require(after.first { $0.id == target.id })
            #expect(voided.status == .voided)
            #expect(voided.lanes == target.lanes)
            #expect(voided.sequence == target.sequence)
            #expect(after.filter { $0.id != target.id }.allSatisfy { $0.status == .queued })
            #expect(try h.rowCount("run") == 0)
            let rows = try h.rows(skip ? "skip-heat" : "delete-heat")
            #expect(rows.map(\.field) == ["status"])
            #expect(rows.map(\.old) == ["queued"] && rows.map(\.new) == ["voided"])
        }
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .done, .voided])
    func onlyAQueuedHeatCanBeSkipped(status: HeatStatus) async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let target = try h.storedHeats()[0]
            try h.setHeatStatus(target.id, status)
            let audit = try h.auditRows().count
            let error = EngineError.heatNotQueued(heatID: Int(target.id), status: status)
            #expect(throws: error) { try h.engine.skipHeat(Int(target.id)) }
            #expect(throws: error) { try h.engine.deleteHeat(Int(target.id)) }
            #expect(try h.auditRows().count == audit)
            #expect(try h.storedHeats()[0].status == status)
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(404)) { try h.engine.skipHeat(404) }
            #expect(throws: EngineError.heatNotFound(404)) { try h.engine.deleteHeat(404) }
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
private func builtFour(_ h: EngineHarness) throws -> (cars: [EntryID], heats: [StoredHeat]) {
    let cars = try h.addReadyCars(4)
    try h.engine.buildSchedule(seed: 3)
    return (cars, try h.storedHeats())
}

private func lanes(_ heat: StoredHeat) -> [EntryID?] { heat.lanes.map { $0.map(EntryID.init) } }

@MainActor
struct EngineScheduleEditLanesTests {
    @Test func aSwapWarnsAndChangesNothingUntilConfirmed() async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            var swapped = lanes(heats[0])
            swapped.swapAt(0, 1)
            let warnings = try h.engine.previewLaneEdit(heat: Int(heats[0].id), lanes: swapped)
            #expect(warnings.count == 4)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.laneEditNeedsConfirmation(warnings)) {
                try h.engine.editLanes(heat: Int(heats[0].id), lanes: swapped)
            }
            #expect(try h.storedHeats() == heats)
            #expect(try h.auditRows().count == audit)
            try h.engine.editLanes(heat: Int(heats[0].id), lanes: swapped, confirmWarnings: true)
            #expect(try h.storedHeats()[0].lanes == swapped.map { $0?.rawValue })
        }
    }

    @Test func anUnchangedLineupIsANoOp() async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            let audit = try h.auditRows().count
            try h.engine.editLanes(heat: Int(heats[0].id), lanes: lanes(heats[0]))
            #expect(try h.storedHeats() == heats)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func leavingACarOutWarnsThatItMissesItsLane() async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            let first = try #require(heats[0].lanes[0])
            let warnings = try h.engine.previewLaneEdit(
                heat: Int(heats[0].id), lanes: [nil] + lanes(heats[0]).dropFirst())
            #expect(warnings == [.missesLane(EntryID(first), lane: 1)])
        }
    }

    @Test func anEditIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            var swapped = lanes(heats[0])
            swapped.swapAt(0, 1)
            let before = try h.auditRows().count
            try h.engine.editLanes(heat: Int(heats[0].id), lanes: swapped, confirmWarnings: true)
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["edit-lanes"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.allSatisfy { $0.entity == "heat_lane" })
            #expect(!rows.isEmpty)
        }
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .done, .voided])
    func onlyAQueuedHeatCanBeEdited(status: HeatStatus) async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            try h.setHeatStatus(heats[0].id, status)
            let id = Int(heats[0].id)
            let error = EngineError.heatNotQueued(heatID: id, status: status)
            #expect(throws: error) { try h.engine.editLanes(heat: id, lanes: lanes(heats[0]).reversed()) }
            #expect(throws: error) { try h.engine.previewLaneEdit(heat: id, lanes: lanes(heats[0])) }
        }
    }

    @Test func aWrongLaneCountIsRefused() async throws {
        try await withEngine { h in
            let (_, heats) = try builtFour(h)
            #expect(throws: EngineError.wrongLaneCount(expected: 4, got: 3)) {
                try h.engine.editLanes(
                    heat: Int(heats[0].id), lanes: Array(lanes(heats[0]).prefix(3)),
                    confirmWarnings: true)
            }
        }
    }

    @Test func aRepeatedCarIsRefusedEvenWhenConfirmed() async throws {
        try await withEngine { h in
            let (cars, heats) = try builtFour(h)
            #expect(throws: EngineError.duplicateCarInHeat(cars[0])) {
                try h.engine.editLanes(
                    heat: Int(heats[0].id), lanes: [cars[0], cars[0], nil, nil], confirmWarnings: true)
            }
        }
    }

    @Test func anAddedCarMustExistAndNotBeRemovedOrWithdrawn() async throws {
        try await withEngine { h in
            let (cars, heats) = try builtFour(h)
            let removed = try h.addReadyCar(number: 20)
            let withdrawn = try h.addReadyCar(number: 21)
            try h.engine.remove(removed, reason: nil)
            try h.engine.withdraw(withdrawn)
            let id = Int(heats[0].id)
            #expect(throws: EngineError.entryNotFound(EntryID(999))) {
                try h.engine.editLanes(heat: id, lanes: [EntryID(999), nil, nil, nil], confirmWarnings: true)
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.editLanes(heat: id, lanes: [removed, nil, nil, nil], confirmWarnings: true)
            }
            #expect(throws: EngineError.entryWithdrawn(withdrawn)) {
                try h.engine.editLanes(heat: id, lanes: [withdrawn, nil, nil, nil], confirmWarnings: true)
            }
            _ = cars
        }
    }

    @Test func aWithdrawnCarAlreadyInTheHeatDoesNotBlockEditingTheOtherLanes() async throws {
        try await withEngine { h in
            let (cars, heats) = try builtFour(h)
            try h.engine.withdraw(cars[0])
            var edited = lanes(heats[0])
            let slot = edited.firstIndex { $0 != cars[0] && $0 != nil }!
            edited[slot] = nil
            try h.engine.editLanes(heat: Int(heats[0].id), lanes: edited, confirmWarnings: true)
            #expect(try h.storedHeats()[0].lanes.contains(cars[0].rawValue))
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(7)) {
                try h.engine.editLanes(heat: 7, lanes: [nil, nil, nil, nil])
            }
        }
    }

    @Test func aHeatThatDoesNotCountNeverWarns() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(2)
            let id = try h.engine.addOneOffHeat(lanes: [cars[0], cars[1], nil, nil])
            try h.engine.editLanes(heat: id, lanes: [cars[1], cars[0], nil, nil])
            #expect(try h.storedHeats().first?.lanes == [cars[1].rawValue, cars[0].rawValue, nil, nil])
        }
    }
}

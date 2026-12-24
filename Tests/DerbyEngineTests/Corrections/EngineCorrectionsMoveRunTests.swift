import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsMoveRun")
struct EngineCorrectionsMoveRunTests {
    private let nothing = LaneSwapOutcome(needsMakeUp: [], makeUpHeats: [])

    @Test func anAcceptedRunMovesToAnEmptyLaneInPlace() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2], acceptedAt: 77)
            let before = try #require(try h.runs(heat).first { $0.lane == 2 })
            let outcome = try h.engine.moveRun(heat: heat.id, from: 2, to: 4)
            #expect(outcome == nothing)
            let after = try #require(try h.runs(heat).first { $0.lane == 4 })
            #expect(after.id == before.id)
            #expect(after.acceptedAt == before.acceptedAt)
            #expect(after.timeUs == before.timeUs)
            #expect(try h.laneRow(heat.id) == [heat.entries[1], nil, nil, heat.entries[2]])
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func theAuditRowsHoldTheLaneBeforeAndAfter() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            let start = try h.auditRows().count
            try h.engine.moveRun(heat: heat.id, from: 2, to: 3)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["move-run"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            let lane = try #require(rows.first { $0.entity == "run" })
            #expect(lane.field == "lane" && lane.old == "2" && lane.new == "3")
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 2)
        }
    }

    @Test(arguments: 2...4) func everyLaneCountAcceptsAnyEmptyTarget(laneCount: Int) async throws {
        try await withEngine { h in
            try h.setLaneCount(laneCount)
            let heat = try h.seedHeat(lanes: [1])
            for target in 2...laneCount {
                try h.engine.moveRun(heat: heat.id, from: target == 2 ? 1 : target - 1, to: target)
                #expect(try h.runs(heat).map(\.lane) == [target])
            }
        }
    }

    @Test func aLaneWithARunIsRefusedAndNothingIsWritten() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            let audit = try h.auditRows().count
            #expect(throws: EngineError.laneOccupied(heat: heat.id, lane: 2)) {
                try h.engine.moveRun(heat: heat.id, from: 1, to: 2)
            }
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aLaneHeldByACarWithoutARunIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2, 3])
            try h.store.database.write {
                try $0.execute(sql: "DELETE FROM run WHERE heat_id = ? AND lane = 3", arguments: [heat.id])
            }
            #expect(throws: EngineError.laneOccupied(heat: heat.id, lane: 3)) {
                try h.engine.moveRun(heat: heat.id, from: 1, to: 3)
            }
        }
    }

    @Test func aLaneKeptForAWithdrawnCarIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 3])
            try h.engine.withdraw(EntryID(heat.entries[3]!))
            try h.store.database.write {
                try $0.execute(sql: "DELETE FROM run WHERE heat_id = ? AND lane = 3", arguments: [heat.id])
            }
            #expect(throws: EngineError.laneOccupied(heat: heat.id, lane: 3)) {
                try h.engine.moveRun(heat: heat.id, from: 1, to: 3)
            }
        }
    }

    @Test func aWithdrawnOrRemovedCarsRunIsNotMoved() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            try h.engine.withdraw(EntryID(heat.entries[1]!))
            try h.engine.remove(EntryID(heat.entries[2]!), reason: nil)
            #expect(throws: EngineError.entryWithdrawn(EntryID(heat.entries[1]!))) {
                try h.engine.moveRun(heat: heat.id, from: 1, to: 3)
            }
            #expect(throws: EngineError.entryRemoved(EntryID(heat.entries[2]!))) {
                try h.engine.moveRun(heat: heat.id, from: 2, to: 3)
            }
        }
    }

    @Test(arguments: [(1, 1), (1, 0), (1, 5)])
    func aSameOrUnknownLaneIsRefused(from: Int, to: Int) async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            let expected: EngineError =
                from == to
                ? .correctionRefused(.invalidLanes(from, to))
                : .invalidLaneResult(lane: to, .unknownLane)
            #expect(throws: expected) { try h.engine.moveRun(heat: heat.id, from: from, to: to) }
        }
    }

    @Test func aLaneWithoutAnAcceptedRunOrAnUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1])
            #expect(throws: EngineError.runNotFound(heat: heat.id, lane: 2)) {
                try h.engine.moveRun(heat: heat.id, from: 2, to: 3)
            }
            #expect(throws: EngineError.heatNotFound(99)) {
                try h.engine.moveRun(heat: 99, from: 1, to: 2)
            }
            let pending = try h.seedHeat(.staged, sequence: 2, lanes: [1], acceptedAt: nil)
            #expect(throws: EngineError.runNotFound(heat: pending.id, lane: 1)) {
                try h.engine.moveRun(heat: pending.id, from: 1, to: 2)
            }
        }
    }

    @Test func aVoidedHeatsRunCanBeMoved() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.voided, lanes: [1])
            try h.engine.moveRun(heat: heat.id, from: 1, to: 2)
            #expect(try h.runs(heat).map(\.lane) == [2])
            #expect(try h.status(heat) == .voided)
        }
    }

    @Test func aSoloMakeUpHeatMovesAndLeavesItsOldLaneToBeMadeUp() async throws {
        try await withEngine { h in
            let (car, solo) = try builtWithSoloReplacement(h)
            let outcome = try h.engine.moveRun(heat: solo, from: 1, to: 2)
            #expect(outcome.needsMakeUp.map(\.entry) == [car])
            #expect(outcome.needsMakeUp.map(\.lanes) == [[1]])
            #expect(outcome.makeUpHeats.isEmpty)
            #expect(try h.laneRow(solo) == [nil, car.rawValue, nil, nil])
        }
    }

    @Test func askingForMakeUpsCreatesTheCountingHeatInTheSameTransaction() async throws {
        try await withEngine { h in
            let (car, solo) = try builtWithSoloReplacement(h)
            let before = try h.storedHeats().count
            let start = try h.auditRows().count
            let outcome = try h.engine.moveRun(heat: solo, from: 1, to: 2, scheduleMakeUps: true)
            #expect(outcome.makeUpHeats.count == 1)
            let made = try #require(try h.storedHeats().last)
            #expect(try h.storedHeats().count == before + 1)
            #expect(made.lanes == [car.rawValue, nil, nil, nil])
            #expect(made.kind == .oneOff && made.counts && made.status == .queued)
            #expect(Set(try h.auditRows().dropFirst(start).map(\.groupID)).count == 1)
        }
    }

    @Test func aMoveOutOfACountedLaneWithAnotherRunNeedsNothing() async throws {
        try await withEngine { h in
            let (_, solo) = try builtWithSoloReplacement(h, voidOriginal: false)
            #expect(try h.engine.moveRun(heat: solo, from: 1, to: 2) == nothing)
        }
    }

    @Test func aRunOffHeatFlagsNoMakeUp() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1], stage: .runoff, counts: false)
            #expect(try h.engine.moveRun(heat: heat.id, from: 1, to: 2, scheduleMakeUps: true) == nothing)
        }
    }

    @Test func aFailedMakeUpRollsBackTheMove() async throws {
        try await withEngine { h in
            let (_, solo) = try builtWithSoloReplacement(h)
            try h.store.database.write {
                try $0.execute(
                    sql: "CREATE TRIGGER refuse_heat BEFORE INSERT ON heat BEGIN SELECT RAISE(ABORT, 'refused'); END"
                )
            }
            let audit = try h.auditRows().count
            let lanes = try h.laneRow(solo)
            #expect(throws: (any Error).self) {
                try h.engine.moveRun(heat: solo, from: 1, to: 2, scheduleMakeUps: true)
            }
            #expect(try h.laneRow(solo) == lanes)
            #expect(try h.allRuns().filter { $0.heatID == Int64(solo) }.map(\.lane) == [1])
            #expect(try h.auditRows().count == audit)
        }
    }

    private func builtWithSoloReplacement(_ h: EngineHarness, voidOriginal: Bool = true) throws
        -> (EntryID, Int)
    {
        try h.addReadyCars(4)
        try h.engine.buildSchedule(seed: 1)
        let heats = try h.storedHeats()
        for heat in heats { try h.acceptPresent(heat.id) }
        let car = try #require(heats[0].lanes[0].map(EntryID.init))
        let original = try #require(heats.first { $0.lanes[0] == car.rawValue })
        let solo = try h.engine.addOneOffHeat(lanes: [car, nil, nil, nil], counts: true)
        try h.acceptPresent(Int64(solo), at: 20)
        if voidOriginal { try h.engine.voidHeat(Int(original.id)) }
        return (car, solo)
    }
}

import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsSwap")
struct EngineCorrectionsSwapTests {
    @Test func aQueuedHeatsLanesAreSwappedWhenNothingIsLost() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.queued, counts: false, withRuns: false)
            let result = try h.engine.swapLanes(heat: heat.id, 1, 2)
            #expect(result == .applied(LaneSwapOutcome(needsMakeUp: [], makeUpHeats: [])))
            let e = heat.entries
            #expect(try h.laneRow(heat.id) == [e[2], e[1], e[3], e[4]])
        }
    }

    @Test func aStagedHeatsLanesAreSwapped() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.staged, counts: false, withRuns: false)
            try h.engine.swapLanes(heat: heat.id, 3, 4)
            let e = heat.entries
            #expect(try h.laneRow(heat.id) == [e[1], e[2], e[4], e[3]])
            #expect(try h.status(heat) == .staged)
        }
    }

    @Test func beforeARunACarCanMoveToAnEmptyLane() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.queued, lanes: [1, 2], counts: false, withRuns: false)
            try h.engine.swapLanes(heat: heat.id, 1, 3)
            #expect(try h.laneRow(heat.id) == [nil, heat.entries[2], heat.entries[1], nil])
        }
    }

    @Test func afterARunAnEmptyLaneCannotBeSwapped() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            let audit = try h.auditRows().count
            #expect(throws: EngineError.correctionRefused(.noCarInLane(3))) {
                try h.engine.swapLanes(heat: heat.id, 1, 3)
            }
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test(arguments: [(1, 1), (0, 2), (1, 5)])
    func invalidLanesAreRefused(a: Int, b: Int) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.queued)
            #expect(throws: EngineError.correctionRefused(.invalidLanes(a, b))) {
                try h.engine.swapLanes(heat: heat.id, a, b)
            }
        }
    }

    @Test(arguments: [HeatStatus.armed, .running, .voided])
    func aHeatInPlayOrVoidedCannotBeSwapped(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.correctionRefused(.swapNotAllowed(status))) {
                try h.engine.swapLanes(heat: heat.id, 1, 2)
            }
        }
    }

    @Test func aStagedHeatWithAPendingResultCannotBeSwapped() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            #expect(throws: EngineError.pendingResultExists(heat: heat.id)) {
                try h.engine.swapLanes(heat: heat.id, 1, 2)
            }
            #expect(try h.laneRow(heat.id) == [1, 2, 3, 4].map { heat.entries[$0] })
        }
    }

    @Test func aSwapThatLosesALaneAsksFirstAndTheProposalAppliesExactlyThatSwap() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let first = try #require(try h.storedHeats().first)
            let result = try h.engine.swapLanes(heat: Int(first.id), 1, 2)
            guard case .needsConfirmation(let proposal) = result else {
                Issue.record("\(result)")
                return
            }
            #expect(!proposal.warnings.isEmpty)
            #expect(try h.storedHeats().first == first)
            try h.engine.confirm(proposal)
            var swapped = first.lanes
            swapped.swapAt(0, 1)
            #expect(try h.storedHeats().first?.lanes == swapped)
        }
    }

    @Test func aProposalGoesStaleWhenTheScheduleChangesFirst() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            guard case .needsConfirmation(let proposal) = try h.engine.swapLanes(heat: Int(heats[0].id), 1, 2)
            else {
                Issue.record("no proposal")
                return
            }
            try h.engine.skipHeat(Int(heats[1].id))
            let audit = try h.auditRows().count
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.auditRows().count == audit)
            #expect(try h.storedHeats().first?.lanes == heats[0].lanes)
        }
    }

    @Test func aStagedProposalConfirmsWhileTheHeatIsStillStaged() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            try h.engine.buildSchedule(seed: 1)
            let first = try #require(try h.storedHeats().first)
            try await h.engine.stageHeat(Int(first.id))
            guard case .needsConfirmation(let proposal) = try h.engine.swapLanes(heat: Int(first.id), 1, 2)
            else {
                Issue.record("no proposal")
                return
            }
            try h.engine.confirm(proposal)
            var swapped = first.lanes
            swapped.swapAt(0, 1)
            #expect(try h.storedHeats().first?.lanes == swapped)
        }
    }

    @Test func afterARunEachTimeMovesToTheCarThatWasReallyInTheLane() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(acceptedAt: 55)
            let before = try h.runs(heat)
            let result = try h.engine.swapLanes(heat: heat.id, 1, 2)
            #expect(result == .applied(LaneSwapOutcome(needsMakeUp: [], makeUpHeats: [])))
            let after = try h.runs(heat)
            #expect(after.map(\.timeUs) == before.map(\.timeUs))
            #expect(after.map(\.lane) == before.map(\.lane))
            #expect(after.map(\.acceptedAt) == before.map(\.acceptedAt))
            #expect(after.map(\.entryID) == [heat.entries[2]!, heat.entries[1]!, heat.entries[3]!, heat.entries[4]!])
            let e = heat.entries
            #expect(try h.laneRow(heat.id) == [e[2], e[1], e[3], e[4]])
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func theAfterRunSwapAuditsEveryRunAndLaneItMoves() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let start = try h.auditRows().count
            try h.engine.swapLanes(heat: heat.id, 3, 4)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["swap-lanes"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            let moves = rows.filter { $0.entity == "run" && $0.field == "entry_id" }
            #expect(moves.count == 2)
            #expect(Set(moves.map(\.old)) == [String(heat.entries[3]!), String(heat.entries[4]!)])
            #expect(Set(moves.map(\.new)) == Set(moves.map(\.old)))
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 4)
        }
    }

    @Test(arguments: 2...4) func everyLaneCountSwapsAfterTheRun(laneCount: Int) async throws {
        try await withEngine { h in
            try h.setLaneCount(laneCount)
            let heat = try h.seedHeat(lanes: Array(1...laneCount))
            try h.engine.swapLanes(heat: heat.id, 1, laneCount)
            let runs = try h.runs(heat)
            #expect(runs.first { $0.lane == 1 }?.entryID == heat.entries[laneCount])
            #expect(runs.first { $0.lane == laneCount }?.entryID == heat.entries[1])
        }
    }

    @Test func aDuplicatedLaneIsFlaggedAndTheMakeUpIsOfferedNotCreated() async throws {
        try await withEngine { h in
            let swapped = try builtAndRaced(h)
            let heats = try h.storedHeats()
            let result = try h.engine.swapLanes(heat: Int(swapped.id), 1, 2)
            guard case .applied(let outcome) = result else {
                Issue.record("\(result)")
                return
            }
            #expect(outcome.needsMakeUp.count == 2)
            #expect(outcome.makeUpHeats.isEmpty)
            #expect(try h.storedHeats().count == heats.count)
        }
    }

    @Test func askingForMakeUpsCreatesOneCountingHeatPerMissingLaneInTheSameTransaction() async throws {
        try await withEngine { h in
            let swapped = try builtAndRaced(h)
            let before = try h.storedHeats().count
            let start = try h.auditRows().count
            let result = try h.engine.swapLanes(heat: Int(swapped.id), 1, 2, scheduleMakeUps: true)
            guard case .applied(let outcome) = result else {
                Issue.record("\(result)")
                return
            }
            #expect(outcome.makeUpHeats.count == 2)
            let made = try h.storedHeats().suffix(2)
            #expect(try h.storedHeats().count == before + 2)
            #expect(made.allSatisfy { $0.kind == .oneOff && $0.counts && $0.status == .queued })
            for need in outcome.needsMakeUp {
                let lanes = made.compactMap { heat in
                    heat.lanes.firstIndex(of: need.entry.rawValue).map { $0 + 1 }
                }
                #expect(lanes == need.lanes)
            }
            #expect(Set(try h.auditRows().dropFirst(start).map(\.groupID)).count == 1)
        }
    }

    @Test func aRunOffSwapFlagsNoMakeUp() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(stage: .runoff, counts: false)
            let result = try h.engine.swapLanes(heat: heat.id, 1, 2, scheduleMakeUps: true)
            #expect(result == .applied(LaneSwapOutcome(needsMakeUp: [], makeUpHeats: [])))
        }
    }

    private func builtAndRaced(_ h: EngineHarness) throws -> StoredHeat {
        try h.addReadyCars(4)
        try h.engine.buildSchedule(seed: 1)
        let heats = try h.storedHeats()
        for heat in heats { try h.acceptPresent(heat.id) }
        return heats[0]
    }
}

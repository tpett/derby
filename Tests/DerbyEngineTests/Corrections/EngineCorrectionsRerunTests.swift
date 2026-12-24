import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsRerun")
struct EngineCorrectionsRerunTests {
    @Test(arguments: 2...4) func rerunningADoneHeatBuildsAOneOffWithTheSameCarsInTheSameLanes(
        laneCount: Int
    ) async throws {
        try await withEngine { h in
            try h.setLaneCount(laneCount)
            let heat = try h.seedHeat(lanes: Array(1...laneCount))
            let outcome = try h.engine.rerunHeat(heat.id)
            guard case .newHeat(let id) = outcome else {
                Issue.record("\(outcome)")
                return
            }
            let made = try #require(try h.storedHeats(laneCount: laneCount).first { $0.id == Int64(id) })
            #expect(made.lanes == (1...laneCount).map { heat.entries[$0] })
            #expect(made.kind == .oneOff && made.status == .queued && made.counts)
            #expect(made.group == "level-1")
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func untilTheReplacementIsAcceptedTheOldRunsStillCount() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            try h.engine.rerunHeat(heat.id)
            let key = CountingKey(entry: EntryID(heat.entries[1]!), stage: .main, lane: 1)
            #expect(try h.countingRuns()[key]?.heatID == heat.id)
        }
    }

    @Test(arguments: [(HeatStage.runoff, false), (.champion, true), (.championRunoff, false), (.main, false)])
    func theRerunKeepsTheStageAndTheCountsFlag(stage: HeatStage, counts: Bool) async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(group: "champion", stage: stage, counts: counts)
            guard case .newHeat(let id) = try h.engine.rerunHeat(heat.id) else {
                Issue.record("no new heat")
                return
            }
            let record = try h.heatRecord(id)
            #expect(record.stage == stage)
            #expect(record.counts == counts)
            #expect(record.groupKey == "champion")
        }
    }

    @Test func theRerunGoesInAsTheNextHeat() async throws {
        try await withEngine { h in
            let done = try h.seedHeat(sequence: 1)
            let later = try h.raceHeat(.queued, sequence: 2)
            guard case .newHeat(let id) = try h.engine.rerunHeat(done.id) else {
                Issue.record("no new heat")
                return
            }
            let order = try h.storedHeats().map(\.id)
            #expect(order == [Int64(done.id), Int64(id), Int64(later.id)])
            #expect(try h.storedHeats().map(\.sequence) == [1, 2, 3])
        }
    }

    @Test func aRerunWithNoQueuedHeatsGoesLast() async throws {
        try await withEngine { h in
            let done = try h.seedHeat(sequence: 4)
            guard case .newHeat(let id) = try h.engine.rerunHeat(done.id) else {
                Issue.record("no new heat")
                return
            }
            #expect(try h.heatRecord(id).sequence == 5)
        }
    }

    @Test func theRerunIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let start = try h.auditRows().count
            try h.engine.rerunHeat(heat.id)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.command)) == ["rerun-heat"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 4)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func rerunningAnInPlayHeatAbortsItBackToStagedAndKeepsTheResultInTheAudit(
        status: HeatStatus
    ) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            let before = try h.storedUnaccepted(heat)
            let outcome = try h.engine.rerunHeat(heat.id)
            #expect(outcome == .aborted)
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat).isEmpty)
            #expect(try h.reconstructedDeletions(command: "rerun-heat") == before)
        }
    }

    @Test func rerunningAStagedHeatWithAPendingResultDiscardsItAndStaysStaged() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            let before = try h.storedUnaccepted(heat)
            #expect(try h.engine.rerunHeat(heat.id) == .discardedPending)
            #expect(try h.status(heat) == .staged)
            #expect(try h.reconstructedDeletions(command: "rerun-heat") == before)
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .voided])
    func aHeatThatHasNotRacedCannotBeRerun(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.correctionRefused(.notRerunnable(status))) {
                try h.engine.rerunHeat(heat.id)
            }
            #expect(try h.auditRows().count == audit)
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test func anUnknownHeatIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(9)) { try h.engine.rerunHeat(9) }
            #expect(throws: EngineError.heatNotFound(9)) {
                try h.engine.rerunCar(EntryID(1), in: 9)
            }
        }
    }

    @Test func aHeatWhoseCarsAreAllGoneCannotBeRerunAndWritesNothing() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            try h.engine.withdraw(EntryID(heat.entries[1]!))
            try h.engine.remove(EntryID(heat.entries[2]!), reason: nil)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.emptyHeat) { try h.engine.rerunHeat(heat.id) }
            #expect(try h.auditRows().count == audit)
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test func aRerunKeepsAWithdrawnCarsLaneSoReinstatingFillsIt() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let gone = heat.entries[3]!
            try h.engine.withdraw(EntryID(gone))
            guard case .newHeat(let id) = try h.engine.rerunHeat(heat.id) else {
                Issue.record("no new heat")
                return
            }
            #expect(try h.laneRow(id)[2] == gone)
            #expect(try h.store.occupiedHeatLanes(heat: Int64(id)).map(\.lane) == [1, 2, 4])
        }
    }

    @Test(arguments: 2...4) func rerunningOneCarKeepsOnlyThatCarInItsLane(laneCount: Int)
        async throws
    {
        try await withEngine { h in
            try h.setLaneCount(laneCount)
            let heat = try h.seedHeat(lanes: Array(1...laneCount))
            let car = heat.entries[2]!
            let id = try h.engine.rerunCar(EntryID(car), in: heat.id)
            let made = try #require(try h.storedHeats(laneCount: laneCount).first { $0.id == Int64(id) })
            #expect(made.lanes == (1...laneCount).map { $0 == 2 ? car : nil })
            #expect(made.kind == .oneOff && made.counts && made.status == .queued)
        }
    }

    @Test func rerunningOneCarKeepsTheRunOffFlagsAndTheOriginalHeat() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(stage: .runoff, counts: false)
            let runs = try h.runs(heat)
            let id = try h.engine.rerunCar(EntryID(heat.entries[1]!), in: heat.id)
            let record = try h.heatRecord(id)
            #expect(record.stage == .runoff && !record.counts)
            #expect(try h.runs(heat) == runs)
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func aCarThatWasNotInTheHeatIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let stranger = EntryID(try h.addEntry(number: 99))
            #expect(throws: EngineError.correctionRefused(.carNotInHeat(stranger))) {
                try h.engine.rerunCar(stranger, in: heat.id)
            }
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test func aWithdrawnOrRemovedCarCannotBeRerun() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let withdrawn = EntryID(heat.entries[1]!)
            let removed = EntryID(heat.entries[2]!)
            try h.engine.withdraw(withdrawn)
            try h.engine.remove(removed, reason: nil)
            #expect(throws: EngineError.entryWithdrawn(withdrawn)) {
                try h.engine.rerunCar(withdrawn, in: heat.id)
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.rerunCar(removed, in: heat.id)
            }
            #expect(try h.rowCount("heat") == 1)
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .armed, .voided])
    func onlyADoneHeatAllowsRerunningOneCar(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.correctionRefused(.notRerunnable(status))) {
                try h.engine.rerunCar(EntryID(heat.entries[1]!), in: heat.id)
            }
        }
    }
}

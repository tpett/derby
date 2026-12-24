import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineChampionBuildTests {
    @Test func aSettledEventBuildsAtOnceAsTheLoggedPlan() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            let before = try h.storedHeats().map(\.sequence).max()!
            let schedules = try h.storedSchedules().count
            let build = try h.builtChampion(seed: 42)

            let finalists = cars.enumerated().map {
                Finalist(entry: $1, level: LevelID(Int64($0 + 1)), place: 1)
            }
            let plan = try Champion.plan(
                finalists: finalists, laneCount: 4, seed: 42, firstSequence: before + 1)
            #expect(build.seed == 42 && build.finalists == finalists && build.replacedHeatIDs.isEmpty)
            let heats = try h.championHeats()
            #expect(heats.count == 5 && build.heatIDs == heats.map { Int($0.id) })
            #expect(heats.map(\.lanes) == plan.map { $0.lanes.map { $0?.rawValue } })
            #expect(heats.map(\.sequence) == plan.map(\.sequence))
            #expect(heats.allSatisfy { $0.group == "champion" && $0.kind == .scheduled && $0.counts })
            #expect(heats.allSatisfy { $0.status == .queued })
            #expect(laneCoverage(heats, laneCount: 4).values.allSatisfy { $0 == [1, 2, 3, 4] })
            #expect(try h.storedSchedules().count == schedules)
        }
    }

    @Test(arguments: 2...4)
    func everyFinalistRunsEveryLaneOnAnyLaneCount(lanes: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = lanes }
            try h.seedFiveLevels()
            try h.builtChampion()
            let heats = try h.championHeats()
            #expect(heats.count == max(5, lanes))
            #expect(laneCoverage(heats, laneCount: lanes).count == 5)
            #expect(laneCoverage(heats, laneCount: lanes).values.allSatisfy { $0 == Array(1...lanes) })
        }
    }

    @Test func theSnapshotShowsTheBuiltRace() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            try h.builtChampion()
            let champion = h.engine.snapshot.champion
            #expect(champion.isBuilt && champion.entrants == cars.sorted())
            #expect(champion.finalistChange == nil)
            #expect(h.engine.snapshot.schedule.heats.filter { $0.stage == .champion }.count == 5)
        }
    }

    @Test func theBuildIsOneAuditedTransactionThatLogsItsSeed() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let rowsBefore = try h.auditRows().count
            try h.builtChampion(seed: .max)
            let rows = try h.auditRows().dropFirst(rowsBefore)
            #expect(Set(rows.map(\.groupID)).count == 1 && rows.allSatisfy { $0.command == "build-champion-race" })
            let heatRows = rows.filter { $0.entity == "heat" }
            #expect(heatRows.count == 5)
            #expect(heatRows.first?.reason == "Champion race, 5 finalists, seed \(UInt64.max)")
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 20)
        }
    }

    @Test func withoutASeedTheEngineDrawsOneAndReportsIt() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            guard case .built(let build) = try h.engine.buildChampionRace() else {
                Issue.record("expected a build")
                return
            }
            let heatRow = try h.auditRows().first { $0.entity == "heat" && $0.reason != nil }
            #expect(heatRow?.reason == "Champion race, 5 finalists, seed \(build.seed)")
        }
    }

    @Test func aDisabledChampionRaceRefusesAndWritesNothing() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.engine.updateSettings { $0.championEnabled = false }
            let before = try h.tablesSnapshot()
            #expect(throws: EngineError.championDisabled) { try h.engine.buildChampionRace(seed: 1) }
            #expect(try h.tablesSnapshot() == before)
        }
    }

    @Test func noFinalistsRefusesEvenWhenLevelsAreUnsettled() async throws {
        try await withEngine { h in
            try h.addReadyCar(number: 1, level: 1)
            #expect(throws: EngineError.championHasNoFinalists) { try h.engine.buildChampionRace(seed: 1) }
            #expect(try h.heatCount(stage: .champion) == 0)
        }
    }

    @Test func unsettledLevelsAskFirstAndWriteNothing() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.addReadyCar(number: 90, level: 1)
            let before = try h.tablesSnapshot()
            let auditBefore = try h.auditRows().count
            let proposal = try h.proposal(seed: 9)
            #expect(proposal.seed == 9)
            #expect(proposal.selection.unsettled == [UnsettledLevel(level: levelOne, reasons: [.unfinished])])
            #expect(proposal.selection.finalistCount == 5)
            #expect(try h.tablesSnapshot() == before && h.auditRows().count == auditBefore)
        }
    }

    @Test func confirmingBuildsTheProposedSeedForTheConfirmedSelection() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            try h.addReadyCar(number: 90, level: 1)
            let proposal = try h.proposal(seed: 9)
            let build = try h.engine.confirm(proposal)
            let finalists = cars.enumerated().map {
                Finalist(entry: $1, level: LevelID(Int64($0 + 1)), place: 1)
            }
            let plan = try Champion.plan(
                finalists: finalists, laneCount: 4, seed: 9,
                firstSequence: try #require(try h.championHeats().first?.sequence))
            #expect(build.seed == 9 && build.finalists == finalists)
            #expect(try h.championHeats().map(\.lanes) == plan.map { $0.lanes.map { $0?.rawValue } })
        }
    }

    @Test func aProposalWhoseFinalistsChangedIsStaleAndWritesNothing() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.addReadyCar(number: 90, level: 1)
            let proposal = try h.proposal()
            try h.seedLevel(1, times: [2_900_000])
            let before = try h.tablesSnapshot()
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.tablesSnapshot() == before)
        }
    }

    @Test func aProposalWhoseUnsettledReasonsChangedIsStaleEvenWithTheSameFinalists() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let extra = try h.addReadyCar(number: 90, level: 1)
            let proposal = try h.proposal()
            try h.engine.withdraw(extra)
            #expect(h.engine.snapshot.champion.selection.finalists == proposal.selection.finalists)
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.heatCount(stage: .champion) == 0)
        }
    }

    @Test func aProposalIsRefusedAfterChampionRaceWasDisabledMeanwhile() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.addReadyCar(number: 90, level: 1)
            let proposal = try h.proposal()
            try h.engine.updateSettings { $0.championEnabled = false }
            #expect(throws: EngineError.championDisabled) { try h.engine.confirm(proposal) }
        }
    }

    @Test func aRebuildAsksFirstThenReplacesTheQueuedHeats() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let first = try h.builtChampion(seed: 1)
            try h.seedLevel(2, times: [2_900_000])
            #expect(h.engine.snapshot.champion.finalistChange != nil)

            let before = try h.tablesSnapshot()
            let proposal = try h.proposal(seed: 2)
            #expect(try h.tablesSnapshot() == before)

            let second = try h.engine.confirm(proposal)
            #expect(second.replacedHeatIDs == first.heatIDs)
            let heats = try h.championHeats()
            #expect(heats.count == 5 && Set(heats.map { Int($0.id) }).isDisjoint(with: first.heatIDs))
            #expect(h.engine.snapshot.champion.finalistChange == nil)
            let removedLanes = try h.auditRows().filter {
                $0.command == "build-champion-race" && $0.entity == "heat_lane" && $0.old != nil
            }
            #expect(removedLanes.count == 20)
        }
    }

    @Test func aRebuildAfterChampionRunsVoidsTheRacedHeatAndKeepsItsRuns() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let first = try h.builtChampion()
            let raced = try #require(try h.championHeats().first).id
            try h.acceptChampionHeat(raced)
            let runsBefore = try h.runCount(heat: raced)
            try h.seedLevel(2, times: [2_900_000])

            let second = try h.engine.confirm(try h.proposal(seed: 2))
            #expect(second.replacedHeatIDs == first.heatIDs.filter { $0 != Int(raced) })
            #expect(second.voidedHeatIDs == [Int(raced)])
            let heats = try h.championHeats()
            #expect(heats.first { $0.id == raced }?.status == .voided)
            #expect(heats.filter { $0.status == .queued }.count == 5 && heats.count == 6)
            #expect(try h.runCount(heat: raced) == runsBefore && runsBefore == 4)
            let update = try h.auditRows().first {
                $0.command == "build-champion-race" && $0.entity == "heat" && $0.field == "status"
            }
            #expect(update?.old == "done" && update?.new == "voided")
            #expect(h.engine.snapshot.champion.entrants.count == 5)
            #expect(h.engine.snapshot.champion.standings?.rows.allSatisfy { $0.isProvisional } == true)
        }
    }

    @Test func aFullyRacedChampionRaceCanStillBeRebuiltAfterConfirmation() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            try h.builtChampion()
            try h.raceChampion(Dictionary(uniqueKeysWithValues: cars.map { ($0.rawValue, 3_300_000) }))
            let old = try h.championHeats()
            let second = try h.engine.confirm(try h.proposal(seed: 2))
            #expect(second.replacedHeatIDs.isEmpty && second.voidedHeatIDs == old.map { Int($0.id) })
            let heats = try h.championHeats()
            #expect(heats.filter { $0.status == .voided }.map(\.id) == old.map(\.id))
            #expect(heats.filter { $0.status == .queued }.count == 5)
        }
    }

    @Test func aProposalIsStaleWhenAChampionHeatWasRacedAfterIt() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            let proposal = try h.proposal(seed: 2)
            try h.acceptChampionHeat(try #require(try h.championHeats().first).id)
            let before = try h.tablesSnapshot()
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(proposal) }
            #expect(try h.tablesSnapshot() == before)
        }
    }

    @Test func aVoidedRacedHeatNeedsNoConfirmationAndIsKept() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let first = try h.builtChampion()
            for id in first.heatIDs { try h.engine.skipHeat(id) }
            let raced = Int64(first.heatIDs[0])
            try h.store.database.write {
                try $0.execute(sql: "UPDATE heat SET status = 'done' WHERE id = ?", arguments: [raced])
            }
            try h.acceptChampionHeat(raced)
            try h.engine.voidHeat(Int(raced))
            let second = try h.builtChampion(seed: 2)
            #expect(second.replacedHeatIDs == Array(first.heatIDs.dropFirst()))
            #expect(try h.runCount(heat: raced) == 4)
            #expect(try h.championHeats().filter { $0.status == .voided }.map(\.id) == [raced])
        }
    }

    @Test func aStagedChampionHeatBlocksTheRebuildAndKeepsEveryHeat() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            let heat = try #require(try h.championHeats().first).id
            try h.addPendingRun(heat, entry: try #require(try h.championHeats().first?.lanes.compactMap { $0 }.first))
            let before = try h.tablesSnapshot()
            #expect(throws: EngineError.heatInProgress(heatID: Int(heat))) {
                try h.engine.buildChampionRace(seed: 2)
            }
            #expect(try h.tablesSnapshot() == before)
        }
    }

    @Test func aStagedHeatAppearingAfterTheProposalBlocksTheConfirmation() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            try h.addReadyCar(number: 90, level: 1)
            let proposal = try h.proposal(seed: 2)
            let heat = try #require(try h.championHeats().first).id
            try h.store.database.write {
                try $0.execute(sql: "UPDATE heat SET status = 'staged' WHERE id = ?", arguments: [heat])
            }
            #expect(throws: EngineError.heatInProgress(heatID: Int(heat))) { try h.engine.confirm(proposal) }
        }
    }

    @Test func theMainScheduleStaysLockedAndLevelMovesLeaveChampionHeatsAlone() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            let champion = try h.championHeats()
            #expect(throws: EngineError.scheduleLocked) { try h.engine.buildSchedule(seed: 1) }
            try h.engine.moveLevel(levelTwo, direction: .up)
            try h.engine.moveLevel(levelOne, .down)
            #expect(try h.championHeats() == champion)
        }
    }

    @Test func openCarsAreNeverFinalists() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.seedRaced(cars: 1, level: nil, class: .open, timeUs: 2_000_000)
            #expect(h.engine.snapshot.champion.selection.finalistCount == 5)
            try h.builtChampion()
            #expect(try h.championHeats().count == 5)
        }
    }
}

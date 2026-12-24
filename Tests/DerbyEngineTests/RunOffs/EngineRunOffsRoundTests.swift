import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRunOffsRoundTests {
    private func noChampion(_ h: EngineHarness, lanes: Int = 4) throws {
        try h.setLaneCount(lanes)
        try h.engine.updateSettings { $0.championEnabled = false }
    }

    private func levelPlaces(_ h: EngineHarness) throws -> [Int64: Int] {
        let state = try h.store.loadScheduleState()
        let heats = state.heats.map {
            Heat(
                id: Int($0.id!), stage: $0.stage, kind: $0.kind, sequence: $0.sequence,
                counts: $0.counts, status: $0.status)
        }
        let standings = Ranking.standings(
            group: .level(LevelID(1)), entries: h.engine.snapshot.roster,
            runs: try h.store.loadRunRecords().map(Run.init(record:)), heats: heats,
            runOffs: try h.storedRounds().map(\.round), settings: h.engine.snapshot.settings)
        return Dictionary(uniqueKeysWithValues: standings.rows.map { ($0.entry.rawValue, $0.place) })
    }

    @Test func anAcceptedRunOffSettlesTheTieAndLeavesTheList() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 3)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 9))
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.awaitingResults])
            try h.acceptRunOff(
                heat: build.heatIDs[0],
                times: [(cars[0], 3_300_000), (cars[1], 3_100_000), (cars[2], 3_200_000)],
                acceptedAt: 100)
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.settled])
            let places = try levelPlaces(h)
            #expect(places[cars[1].rawValue] == 1 && places[cars[2].rawValue] == 2 && places[cars[0].rawValue] == 3)
        }
    }

    @Test func aRunOffThatTiesIsRacedAgainUntilItSettles() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let first = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: first.heatIDs[0], times: [(cars[0], 3_100_000), (cars[1], 3_100_000)], acceptedAt: 100)
            let again = try h.onlyTie()
            #expect(again.openRound == nil && again.racedRounds == 1 && again.entries == cars)
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.tiedAgain])

            let second = try h.engine.buildRunOff(for: again, lanes: .randomDraw(seed: 2))
            #expect(second.roundID != first.roundID)
            #expect(try h.onlyTie().openRound?.heatIDs == Set(second.heatIDs))
            try h.acceptRunOff(
                heat: second.heatIDs[0], times: [(cars[0], 3_300_000), (cars[1], 3_200_000)], acceptedAt: 200)
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.tiedAgain, .settled])
            #expect(try levelPlaces(h) == [cars[1].rawValue: 1, cars[0].rawValue: 2])
        }
    }

    @Test func aPartialSplitLeavesOnlyTheStillTiedCarsForTheNextRunOff() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 3)
            let first = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: first.heatIDs[0],
                times: [(cars[0], 3_000_000), (cars[1], 3_100_000), (cars[2], 3_100_000)],
                acceptedAt: 100)
            let rest = try h.onlyTie()
            #expect(rest.entries == [cars[1], cars[2]] && rest.place == 2)
            try h.engine.buildRunOff(for: rest, lanes: .randomDraw(seed: 4))
            #expect(try h.storedRounds().map(\.entries) == [cars, [cars[1], cars[2]]])
        }
    }

    @Test func aRunOffAcrossSeveralHeatsOrdersByTimeOnceEveryHeatIsAccepted() async throws {
        try await withEngine { h in
            try noChampion(h, lanes: 2)
            let cars = try h.seedRaced(cars: 5)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 11))
            #expect(build.heatIDs.count == 3)
            let times = Dictionary(
                uniqueKeysWithValues: cars.enumerated().map { ($0.element, 3_000_000 + $0.offset * 50_000) })
            let heats = try h.runOffHeats()
            for (index, heat) in heats.enumerated() {
                let members = heat.lanes.compactMap { $0 }.map(EntryID.init)
                try h.acceptRunOff(
                    heat: Int(heat.id), times: members.map { ($0, times[$0]!) }, acceptedAt: 100 + Int64(index))
                if index < heats.count - 1 {
                    #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.awaitingResults])
                    #expect(try h.onlyTie().entries == cars)
                }
            }
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            let places = try levelPlaces(h)
            #expect(cars.enumerated().allSatisfy { places[$0.element.rawValue] == $0.offset + 1 })
        }
    }

    @Test func aDNFInTheRunOffLosesToAFinisher() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: build.heatIDs[0], times: [(cars[0], nil), (cars[1], 3_100_000)], acceptedAt: 100)
            #expect(try levelPlaces(h) == [cars[1].rawValue: 1, cars[0].rawValue: 2])
        }
    }

    @Test func aRunOffNeverChangesTheMainAverages() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let before = try levelRows(h)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: build.heatIDs[0], times: [(cars[0], 1_000_000), (cars[1], 2_000_000)], acceptedAt: 100)
            #expect(try levelRows(h) == before)
        }
    }

    private func levelRows(_ h: EngineHarness) throws -> [CarScore] {
        let heats = try h.store.loadScheduleState().heats.map {
            Heat(
                id: Int($0.id!), stage: $0.stage, kind: $0.kind, sequence: $0.sequence,
                counts: $0.counts, status: $0.status)
        }
        let runs = try h.store.loadRunRecords().map(Run.init(record:))
        return h.engine.snapshot.roster.map {
            Scoring.score(
                entry: $0.id, runs: runs, heats: heats, laneCount: 4,
                dropSlowest: h.engine.snapshot.settings.dropSlowest)
        }
    }

    @Test func aCorrectionThatBreaksTheTieMakesTheRunOffStaleButKeepsItsHeats() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.store.database.write {
                try $0.execute(
                    sql: "UPDATE run SET time_us = 3500000 WHERE entry_id = ?",
                    arguments: [cars[1].rawValue])
            }
            try h.engine.reload()
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.stale])
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(try h.storedRounds().count == 1 && h.runOffHeats().count == 1)
            #expect(try h.runOffHeats().first?.status == .queued)
            #expect(h.engine.snapshot.runOffs.rounds[0].heatIDs == build.heatIDs)
        }
    }

    @Test func aStaleRunOffIsNotAppliedAndTheNewTieNeedsItsOwn() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 3)
            let stale = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: stale.heatIDs[0],
                times: [(cars[0], 3_300_000), (cars[1], 3_100_000), (cars[2], 3_200_000)],
                acceptedAt: 100)
            try h.engine.withdraw(cars[2])
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.stale])
            let tie = try h.onlyTie()
            #expect(tie.entries == [cars[0], cars[1]] && tie.openRound == nil)
            #expect(try levelPlaces(h)[cars[0].rawValue] == 1)

            let fresh = try h.engine.buildRunOff(for: tie, lanes: .randomDraw(seed: 2))
            #expect(fresh.roundID != stale.roundID)
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.stale, .awaitingResults])
        }
    }

    @Test func aRunOffWhoseHeatsWereAllSkippedNeedsANewOne() async throws {
        try await withEngine { h in
            try noChampion(h)
            try h.seedRaced(cars: 2)
            let first = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            for id in first.heatIDs { try h.engine.skipHeat(id) }
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.abandoned])
            let tie = try h.onlyTie()
            #expect(tie.openRound == nil)
            let second = try h.engine.buildRunOff(for: tie, lanes: .randomDraw(seed: 2))
            #expect(second.roundID != first.roundID)
        }
    }

    @Test func aRerunOfARunOffHeatJoinsTheRoundAndItsResultCounts() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: build.heatIDs[0], times: [(cars[0], 3_100_000), (cars[1], 3_200_000)], acceptedAt: 100)
            #expect(try levelPlaces(h) == [cars[0].rawValue: 1, cars[1].rawValue: 2])

            guard case .newHeat(let again) = try h.engine.rerunHeat(build.heatIDs[0]) else {
                Issue.record("expected a new heat")
                return
            }
            #expect(try h.storedRounds()[0].heatIDs == (build.heatIDs + [again]).sorted())
            try h.acceptRunOff(
                heat: again, times: [(cars[0], 3_400_000), (cars[1], 3_300_000)], acceptedAt: 200)
            #expect(try levelPlaces(h) == [cars[1].rawValue: 1, cars[0].rawValue: 2])
        }
    }

    @Test func rerunningOneCarOfARunOffHeatJoinsTheRound() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            try h.acceptRunOff(
                heat: build.heatIDs[0], times: [(cars[0], 3_100_000), (cars[1], 3_200_000)], acceptedAt: 100)
            let again = try h.engine.rerunCar(cars[0], in: build.heatIDs[0])
            #expect(try h.storedRounds()[0].heatIDs.contains(again))
        }
    }

    @Test func aRunOffHeatRacedThroughTheEngineSettlesTheTie() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(
                for: try h.onlyTie(), lanes: .judgeChoice([runOffSlots([1: cars[0].rawValue, 2: cars[1].rawValue])]))
            let id = build.heatIDs[0]
            _ = try await h.engine.stageHeat(id)
            try h.engine.accept(
                heat: id,
                typed: [TypedLaneResult(lane: 1, time: "3.3"), TypedLaneResult(lane: 2, time: "3.2")])
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(try levelPlaces(h) == [cars[1].rawValue: 1, cars[0].rawValue: 2])
        }
    }

    @Test func theSnapshotPublishesEachRoundWithItsDraw() async throws {
        try await withEngine { h in
            try noChampion(h)
            let cars = try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 6))
            let info = try #require(h.engine.snapshot.runOffs.rounds.first)
            #expect(info.id == build.roundID && info.entries == cars && info.heatIDs == build.heatIDs)
            #expect(info.method == .randomDraw && info.seed == 6 && info.status == .awaitingResults)
        }
    }
}

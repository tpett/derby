import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineChampionRunOffTests {
    /// Five finalists raced so that the cars at `times` tie; others finish behind.
    private func raced(_ h: EngineHarness, tied times: [Int: Int]) async throws -> [EntryID] {
        let cars = try h.seedFiveLevels()
        try h.builtChampion()
        var byCar: [Int64: Int] = [:]
        for (index, car) in cars.enumerated() { byCar[car.rawValue] = times[index] ?? 3_900_000 + index * 10_000 }
        try h.raceChampion(byCar)
        return cars
    }

    private func championTie(_ h: EngineHarness) throws -> RunOffTie {
        let ties = h.engine.snapshot.runOffs.ties.filter { $0.group == .champion }
        try #require(ties.count == 1)
        return ties[0]
    }

    @Test func aTieForAPodiumPlaceIsListedUnderTheChampionGroup() async throws {
        try await withEngine { h in
            let cars = try await raced(h, tied: [0: 3_000_000, 1: 3_000_000])
            let tie = try championTie(h)
            #expect(tie.place == 1 && tie.entries == [cars[0], cars[1]])
            #expect(h.engine.snapshot.runOffs.ties.allSatisfy { $0.group == .champion })
        }
    }

    @Test func aTieBelowThePodiumIsNotListed() async throws {
        try await withEngine { h in
            _ = try await raced(h, tied: [0: 3_000_000, 1: 3_100_000, 2: 3_200_000, 3: 3_800_000, 4: 3_800_000])
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
        }
    }

    @Test func theRunOffIsAChampionRunOffHeatInTheChampionGroup() async throws {
        try await withEngine { h in
            let cars = try await raced(h, tied: [0: 3_000_000, 1: 3_000_000])
            let build = try h.engine.buildRunOff(for: try championTie(h), lanes: .randomDraw(seed: 4))
            let heats = try h.store.database.read {
                try HeatRecord.filter(Column("stage") == "champion_runoff").fetchAll($0)
            }
            #expect(heats.count == 1 && build.heatIDs == [Int(heats[0].id!)])
            #expect(heats[0].groupKey == "champion" && heats[0].kind == .oneOff && !heats[0].counts)
            #expect(try h.heatCount(stage: .runoff) == 0)
            let stored = try #require(try h.storedRounds().first)
            #expect(stored.entries == [cars[0], cars[1]] && stored.heatIDs == build.heatIDs)
            #expect(try championTie(h).openRound?.heatIDs == Set(build.heatIDs))
        }
    }

    @Test func theChampionRunOffSettlesTheChampionStandingsOnly() async throws {
        try await withEngine { h in
            let cars = try await raced(h, tied: [0: 3_000_000, 1: 3_000_000])
            let build = try h.engine.buildRunOff(for: try championTie(h), lanes: .randomDraw(seed: 4))
            try h.acceptRunOff(
                heat: build.heatIDs[0], times: [(cars[0], 3_300_000), (cars[1], 3_200_000)], acceptedAt: 30)
            let rows = try #require(h.engine.snapshot.champion.standings).rows
            #expect(Array(rows.map(\.entry).prefix(2)) == [cars[1], cars[0]])
            #expect(Array(rows.map(\.place).prefix(2)) == [1, 2])
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(h.engine.snapshot.runOffs.rounds.map(\.status) == [.settled])
        }
    }

    @Test func aRunOffThatTiesAgainListsTheTieAgainAndCanBeRebuilt() async throws {
        try await withEngine { h in
            let cars = try await raced(h, tied: [0: 3_000_000, 1: 3_000_000])
            let first = try h.engine.buildRunOff(for: try championTie(h), lanes: .randomDraw(seed: 4))
            try h.acceptRunOff(
                heat: first.heatIDs[0], times: [(cars[0], 3_100_000), (cars[1], 3_100_000)], acceptedAt: 30)
            let tie = try championTie(h)
            #expect(tie.openRound == nil && tie.racedRounds == 1)
            let second = try h.engine.buildRunOff(for: tie, lanes: .randomDraw(seed: 5))
            #expect(second.roundID != first.roundID)
            #expect(try h.heatCount(stage: .championRunoff) == 2)
        }
    }

    @Test func aLevelRunOffAndAChampionRunOffForTheSameCarsStayApart() async throws {
        try await withEngine { h in
            let cars = try h.seedLevel(1, times: [3_000_000, 3_000_000])
            try h.seedLevel(2, times: [3_100_000])
            try h.builtChampion()
            try h.raceChampion(Dictionary(uniqueKeysWithValues: cars.map { ($0.rawValue, 3_300_000) }))
            let ties = h.engine.snapshot.runOffs.ties
            #expect(ties.map(\.group) == [.level(levelOne), .champion])
            let level = try h.engine.buildRunOff(for: ties[0], lanes: .randomDraw(seed: 1))
            #expect(try h.heatCount(stage: .runoff) == 1 && h.heatCount(stage: .championRunoff) == 0)
            try h.acceptRunOff(
                heat: level.heatIDs[0], times: [(cars[0], 3_000_000), (cars[1], 3_100_000)], acceptedAt: 30)

            let remaining = h.engine.snapshot.runOffs.ties
            #expect(remaining.map(\.group) == [.champion])
            let champion = try h.engine.buildRunOff(for: remaining[0], lanes: .randomDraw(seed: 2))
            #expect(try h.heatCount(stage: .championRunoff) == 1 && champion.heatIDs != level.heatIDs)
            #expect(h.engine.snapshot.champion.standings?.rows.prefix(2).map(\.place) == [1, 1])
        }
    }

    @Test func aStaleChampionTieIsRefused() async throws {
        try await withEngine { h in
            _ = try await raced(h, tied: [0: 3_000_000, 1: 3_000_000])
            let tie = try championTie(h)
            try h.store.database.write {
                try $0.execute(
                    sql: """
                        UPDATE run SET time_us = 2900000 WHERE entry_id = ? AND lane = 1
                        AND heat_id IN (SELECT id FROM heat WHERE stage = 'champion')
                        """, arguments: [tie.entries[0].rawValue])
            }
            try h.engine.reload()
            #expect(throws: EngineError.runOffTieNotCurrent) { try h.engine.buildRunOff(for: tie) }
        }
    }
}

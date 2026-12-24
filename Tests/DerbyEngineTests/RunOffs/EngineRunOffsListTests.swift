import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRunOffsListTests {
    @Test(arguments: 2...4)
    func aTieForAnAwardPlaceIsListedForEveryLaneCount(lanes: Int) async throws {
        try await withEngine { h in
            try h.setLaneCount(lanes)
            try h.engine.updateSettings { $0.championEnabled = false }
            let cars = try h.seedRaced(cars: lanes)
            try h.seedRaced(cars: 1, timeUs: 4_000_000)
            let tie = try h.onlyTie()
            #expect(tie.group == .level(LevelID(1)))
            #expect(tie.place == 1)
            #expect(tie.entries == cars)
            #expect(tie.openRound == nil && tie.racedRounds == 0)
        }
    }

    @Test func aTieBelowTheAwardPlacesIsNotListed() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.awardsPerLevel = 1
                $0.championEnabled = false
            }
            try h.seedRaced(cars: 1, timeUs: 3_000_000)
            try h.seedRaced(cars: 2, timeUs: 3_500_000)
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
        }
    }

    @Test func aTieAcrossTheFinalistCutAloneIsNeverListed() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.awardsPerLevel = 1
                $0.finalistsPerLevel = 2
                $0.championEnabled = true
            }
            try h.seedRaced(cars: 1, timeUs: 3_000_000)
            try h.seedRaced(cars: 2, timeUs: 3_500_000)
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
        }
    }

    @Test func anAwardTieIsListedWithTheChampionRaceOn() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.championEnabled = true }
            let cars = try h.seedRaced(cars: 2)
            #expect(try h.onlyTie().entries == cars)
        }
    }

    @Test func everyLevelAndOpenListsItsOwnTies() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.championEnabled = false }
            let foxes = try h.seedRaced(cars: 2, level: 1)
            let hawks = try h.seedRaced(cars: 3, level: 2)
            let open = try h.seedRaced(cars: 2, level: nil, class: .open)
            let ties = h.engine.snapshot.runOffs.ties
            #expect(ties.map(\.group) == [.level(LevelID(1)), .level(LevelID(2)), .open])
            #expect(ties.map(\.entries) == [foxes, hawks, open])
        }
    }

    @Test func carsStillRacingAreNotListed() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1)
            try h.addEntry(number: 2)
            try h.engine.reload()
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
            #expect(h.engine.snapshot.runOffs.rounds.isEmpty)
        }
    }

    @Test func aWithdrawnCarLeavesTheTie() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.championEnabled = false }
            let cars = try h.seedRaced(cars: 3)
            try h.engine.withdraw(cars[2])
            #expect(try h.onlyTie().entries == Array(cars[0..<2]))
        }
    }

    @Test func aCorrectionThatBreaksTheTieRemovesItFromTheList() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.championEnabled = false }
            let cars = try h.seedRaced(cars: 2)
            try h.store.database.write {
                try $0.execute(
                    sql: "UPDATE run SET time_us = 3500000 WHERE entry_id = ?",
                    arguments: [cars[1].rawValue])
            }
            try h.engine.reload()
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
        }
    }
}

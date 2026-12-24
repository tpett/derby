import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineChampionStalenessTests {
    @Test func noRaceBuiltMeansNoWarning() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.seedLevel(1, times: [2_900_000])
            #expect(h.engine.snapshot.champion.finalistChange == nil)
        }
    }

    @Test func aFasterCarAppearingAfterTheBuildWarnsAndChangesNothing() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            try h.builtChampion()
            let heats = try h.championHeats()
            let faster = try h.seedLevel(1, times: [2_900_000])[0]
            let change = try #require(h.engine.snapshot.champion.finalistChange)
            #expect(change == FinalistChange(added: [faster], removed: [cars[0]]))
            #expect(try h.championHeats() == heats)
        }
    }

    @Test func withdrawingAFinalistWarnsAndTheRaceKeepsTheCarInItsLanes() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            let runnerUp = try h.seedLevel(1, times: [3_150_000])[0]
            try h.builtChampion()
            let heats = try h.championHeats()
            try h.engine.withdraw(cars[0])
            #expect(
                h.engine.snapshot.champion.finalistChange
                    == FinalistChange(added: [runnerUp], removed: [cars[0]]))
            #expect(try h.championHeats() == heats)
            _ = try h.engine.reinstate(cars[0])
            #expect(h.engine.snapshot.champion.finalistChange == nil)
        }
    }

    @Test func changingTheFinalistCountPerLevelWarns() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let extra = try h.seedLevel(1, times: [3_150_000])[0]
            try h.builtChampion()
            try h.engine.updateSettings { $0.finalistsPerLevel = 2 }
            #expect(
                h.engine.snapshot.champion.finalistChange
                    == FinalistChange(added: [extra], removed: []))
            try h.engine.updateSettings { $0.finalistsPerLevel = 1 }
            #expect(h.engine.snapshot.champion.finalistChange == nil)
        }
    }

    @Test func theWarningSurvivesDisablingTheChampionRace() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            try h.seedLevel(1, times: [2_900_000])
            try h.engine.updateSettings { $0.championEnabled = false }
            #expect(h.engine.snapshot.champion.isBuilt && h.engine.snapshot.champion.finalistChange != nil)
        }
    }

    @Test func aRaceWhoseHeatsWereAllSkippedCountsAsNotBuilt() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let build = try h.builtChampion()
            for id in build.heatIDs { try h.engine.skipHeat(id) }
            try h.seedLevel(1, times: [2_900_000])
            let champion = h.engine.snapshot.champion
            #expect(!champion.isBuilt && champion.entrants.isEmpty && champion.finalistChange == nil)
            let rebuilt = try h.builtChampion(seed: 2)
            #expect(rebuilt.replacedHeatIDs == build.heatIDs)
        }
    }

    @Test func championStandingsAreNilUntilBuiltAndIgnoreTheMainRace() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            #expect(h.engine.snapshot.champion.standings == nil)
            try h.builtChampion()
            try h.raceChampion(
                Dictionary(uniqueKeysWithValues: cars.enumerated().map { ($1.rawValue, 3_900_000 - $0 * 100_000) }))
            let rows = try #require(h.engine.snapshot.champion.standings).rows
            #expect(rows.map(\.entry) == cars.reversed())
        }
    }

    @Test func aTimeCorrectionThatChangesTheFinalistWarnsExactlyAndTouchesNothingBuilt() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            let runnerUp = try h.seedLevel(1, times: [3_150_000])[0]
            try h.builtChampion()
            try h.raceChampion(Dictionary(uniqueKeysWithValues: cars.map { ($0.rawValue, 3_300_000) }))
            let heats = try h.championHeats()
            let runs = try h.championRuns()

            for lane in [1, 2] {
                try h.engine.editRun(
                    heat: try h.mainHeat(of: cars[0], lane: lane), lane: lane, time: "9.0",
                    outcome: .finished)
            }
            #expect(
                h.engine.snapshot.champion.finalistChange
                    == FinalistChange(added: [runnerUp], removed: [cars[0]]))
            #expect(try h.championHeats() == heats && h.championRuns() == runs)

            for lane in [1, 2] {
                try h.engine.editRun(
                    heat: try h.mainHeat(of: cars[0], lane: lane), lane: lane, time: "3.1",
                    outcome: .finished)
            }
            #expect(h.engine.snapshot.champion.finalistChange == nil)
            #expect(try h.championHeats() == heats && h.championRuns() == runs)
        }
    }

    @Test func aCorrectionBeforeAnyBuildPublishesNoWarningButMovesTheSelection() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            let runnerUp = try h.seedLevel(1, times: [3_150_000])[0]
            for lane in [1, 2] {
                try h.engine.editRun(
                    heat: try h.mainHeat(of: cars[0], lane: lane), lane: lane, time: "9.0",
                    outcome: .finished)
            }
            let champion = h.engine.snapshot.champion
            #expect(champion.finalistChange == nil && !champion.isBuilt)
            #expect(champion.selection.finalists.first?.entry == runnerUp)
        }
    }

    @Test func aFinalistCorrectedToOpenIsReportedAndLeavesTheChampionRace() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            try h.builtChampion()
            let heats = try h.championHeats()
            try h.raceChampion(Dictionary(uniqueKeysWithValues: cars.map { ($0.rawValue, 3_000_000) }))
            let runs = try h.championRuns()

            _ = try h.engine.moveToOpen(cars[0])
            #expect(h.engine.snapshot.champion.finalistChange == FinalistChange(added: [], removed: [cars[0]]))
            let rows = try #require(h.engine.snapshot.champion.standings).rows
            #expect(!rows.map(\.entry).contains(cars[0]) && rows.count == 4)
            #expect(rows.map(\.place) == [1, 1, 1, 1])
            #expect(h.engine.snapshot.runOffs.ties.allSatisfy { !$0.entries.contains(cars[0]) })
            #expect(try h.championHeats().map(\.lanes) == heats.map(\.lanes))
            #expect(try h.championRuns() == runs)
        }
    }
}

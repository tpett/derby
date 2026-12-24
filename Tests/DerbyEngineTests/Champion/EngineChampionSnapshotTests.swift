import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineChampionSnapshotTests {
    @Test func fiveFinalistsOnFourLanesIsFiveHeats() async throws {
        try await withEngine { h in
            let cars = try h.seedFiveLevels()
            let champion = h.engine.snapshot.champion
            #expect(champion.isEnabled && !champion.isBuilt)
            #expect(champion.selection.finalists.map(\.entry) == cars)
            #expect(champion.selection.finalistCount == 5 && champion.heatCount == 5)
            #expect(!champion.selection.isSmallFinal && !champion.selection.needsConfirmation)
        }
    }

    @Test(arguments: 2...4)
    func aSmallFinalIsFlaggedAndTheHeatCountFollowsTheLanes(lanes: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = lanes }
            try h.seedLevel(1, times: [3_000_000])
            try h.seedLevel(2, times: [3_100_000])
            let champion = h.engine.snapshot.champion
            #expect(champion.selection.finalistCount == 2 && champion.selection.isSmallFinal)
            #expect(champion.selection.levelsWithoutFinalists.count == 3)
            #expect(champion.heatCount == max(2, lanes))
        }
    }

    @Test func noRacingMeansNoFinalistsAndNoHeats() async throws {
        try await withEngine { h in
            let champion = h.engine.snapshot.champion
            #expect(champion.selection.finalists.isEmpty && champion.heatCount == 0)
        }
    }

    @Test func theSelectionIsRecomputedAfterEveryCommand() async throws {
        try await withEngine { h in
            try h.seedLevel(1, times: [3_000_000, 3_100_000])
            #expect(h.engine.snapshot.champion.selection.finalistCount == 1)
            try h.engine.updateSettings { $0.finalistsPerLevel = 2 }
            #expect(h.engine.snapshot.champion.selection.finalistCount == 2)
        }
    }

    @Test func aDisabledChampionRaceWithNothingBuiltPublishesNothing() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.engine.updateSettings { $0.championEnabled = false }
            let champion = h.engine.snapshot.champion
            #expect(!champion.isEnabled && !champion.isBuilt)
            #expect(champion.selection.finalists.isEmpty && champion.heatCount == 0)
        }
    }

    @Test func aTieAcrossTheCutIsUnsettledAndNeverOffersARunOff() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.finalistsPerLevel = 2
                $0.awardsPerLevel = 1
            }
            let cars = try h.seedLevel(1, times: [3_000_000, 3_500_000, 3_500_000])
            let selection = h.engine.snapshot.champion.selection
            #expect(selection.finalists.map(\.entry) == cars)
            #expect(selection.unsettled == [UnsettledLevel(level: levelOne, reasons: [.tied])])
            #expect(h.engine.snapshot.runOffs.ties.isEmpty)
        }
    }

    @Test func anUnfinishedCarAndAVoidedHeatAreListedAsUnsettled() async throws {
        try await withEngine { h in
            try h.seedLevel(1, times: [3_000_000])
            try h.addReadyCar(number: 90, level: 1)
            try h.seedLevel(2, times: [3_100_000])
            try h.store.database.write {
                try $0.execute(
                    sql:
                        "UPDATE heat SET status = 'voided' WHERE id = (SELECT MIN(id) FROM heat WHERE group_key = 'level-2')"
                )
            }
            try h.engine.reload()
            let unsettled = h.engine.snapshot.champion.selection.unsettled
            #expect(unsettled.map(\.level) == [levelOne, levelTwo])
            #expect(unsettled.map(\.reasons) == [[.unfinished], [.voided]])
        }
    }
}

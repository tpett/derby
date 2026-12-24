import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class ChampionModelTests: XCTestCase {
    private func settled(_ f: SettingsFixture) throws {
        try f.raceMainCar(1, level: 1, timeUs: 3_000_000)
        try f.raceMainCar(2, level: 2, timeUs: 3_100_000)
    }

    func testNothingRacedMeansNoFinalistsAndABlockedButtonWithItsReason() async throws {
        try await withSettingsFixture { f in
            let m = ChampionModel(engine: f.engine)
            XCTAssertEqual(m.finalistText, "No finalists yet")
            XCTAssertEqual(
                m.buildBlocker, "No car has finished a run yet, so there is nobody to race.")
            m.requestBuild()
            XCTAssertNil(m.confirmation)
            XCTAssertTrue(f.championHeats.isEmpty)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testTurnedOffInSettingsBlocksWithThatReason() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            try f.engine.updateSettings { $0.championEnabled = false }
            let m = ChampionModel(engine: f.engine)
            XCTAssertEqual(m.buildBlocker, "Turn on the champion race in Event Settings.")
        }
    }

    func testSettledLevelsBuildAtOnceWithoutAskingAndReportTheHeatCount() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            XCTAssertNil(m.buildBlocker)
            XCTAssertEqual(m.buildLabel, "Build champion race")
            XCTAssertEqual(m.finalistText, "2 finalists")
            XCTAssertEqual(m.heatText, "4 heats")
            m.requestBuild()
            XCTAssertNil(m.confirmation)
            XCTAssertEqual(f.championHeats.count, 4)
            XCTAssertEqual(m.message, .init(text: "Built the champion race: 4 heats.", isError: false))
            XCTAssertEqual(m.buildLabel, "Rebuild champion race")
        }
    }

    func testOneFinalistIsSingularAndOneHeatPerLaneStillApplies() async throws {
        try await withSettingsFixture { f in
            try f.raceMainCar(1)
            let m = ChampionModel(engine: f.engine)
            XCTAssertEqual(m.finalistText, "1 finalist")
            XCTAssertEqual(m.heatText, "4 heats")
        }
    }

    func testHeatCountFollowsTheLaneCount() async throws {
        for lanes in 2...4 {
            try await withSettingsFixture { f in
                try f.engine.updateSettings { $0.laneCount = lanes }
                try self.settled(f)
                let m = ChampionModel(engine: f.engine)
                XCTAssertEqual(m.heatText, "\(lanes) heats")
                m.requestBuild()
                XCTAssertEqual(f.championHeats.count, lanes)
                XCTAssertTrue(f.championHeats.allSatisfy { $0.lanes.count == lanes })
            }
        }
    }

    func testSmallFinalIsWarnedBeforeBuilding() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            XCTAssertEqual(
                m.smallFinalWarning,
                "Small final: no finalist from Mountain Lions, Navigators, Adventurers. Only 2 cars will race."
            )
        }
    }

    func testUnsettledLevelAsksInsteadOfBlockingAndWritesNothingUntilConfirmed() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            try f.readyCar(90, level: 1)
            let m = ChampionModel(engine: f.engine)
            XCTAssertNil(m.buildBlocker)
            m.requestBuild()
            let sheet = try XCTUnwrap(m.confirmation)
            XCTAssertEqual(
                sheet.unsettled,
                [.init(levelName: "Foxes", reasons: ["Cars still have heats to run"])])
            XCTAssertEqual(sheet.finalistCount, 2)
            XCTAssertTrue(f.championHeats.isEmpty)
            m.confirm()
            XCTAssertNil(m.confirmation)
            XCTAssertEqual(f.championHeats.count, 4)
        }
    }

    func testTieAcrossTheCutIsListedAndBothCarsRace() async throws {
        try await withSettingsFixture { f in
            try f.raceMainCar(1, level: 1)
            try f.raceMainCar(2, level: 1)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            let sheet = try XCTUnwrap(m.confirmation)
            XCTAssertEqual(sheet.unsettled, [.init(levelName: "Foxes", reasons: ["A tie is not settled"])])
            XCTAssertEqual(sheet.levels.first?.text, "Foxes: 2 finalists")
        }
    }

    func testCancelLeavesEverythingAsItWas() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            try f.readyCar(90, level: 1)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            m.cancel()
            XCTAssertNil(m.confirmation)
            XCTAssertTrue(f.championHeats.isEmpty)
            m.confirm()
            XCTAssertTrue(f.championHeats.isEmpty)
        }
    }

    func testStandingsChangingUnderTheSheetIsRefusedAndAskingAgainShowsTheNewList() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            try f.readyCar(90, level: 1)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            try f.raceMainCar(3, level: 3)
            m.confirm()
            XCTAssertNil(m.confirmation)
            XCTAssertTrue(f.championHeats.isEmpty)
            XCTAssertEqual(
                m.message,
                .init(
                    text:
                        "The standings changed while you were deciding. Build the champion race again to review the new list.",
                    isError: true))
            m.requestBuild()
            XCTAssertEqual(m.confirmation?.finalistCount, 3)
        }
    }

    func testRebuildAsksAndDeletesTheUnracedHeats() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            let first = Set(f.championHeats.map(\.id))
            m.requestBuild()
            let sheet = try XCTUnwrap(m.confirmation)
            XCTAssertTrue(sheet.unsettled.isEmpty)
            XCTAssertEqual(
                sheet.rebuildWarning,
                "Building again deletes the 4 champion heats that have not run.")
            XCTAssertEqual(Set(f.championHeats.map(\.id)), first)
            m.confirm()
            XCTAssertEqual(f.championHeats.count, 4)
            XCTAssertTrue(Set(f.championHeats.map(\.id)).isDisjoint(with: first))
        }
    }

    func testRebuildAfterTheRaceWasRunVoidsItsHeatsAndKeepsThemListed() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            try f.raceChampionHeats()
            m.requestBuild()
            XCTAssertEqual(
                m.confirmation?.rebuildWarning,
                "Building again voids the 4 champion heats already raced. Their runs are kept but leave the champion standings."
            )
            m.confirm()
            XCTAssertEqual(f.championHeats.filter { $0.status == .voided }.count, 4)
            XCTAssertEqual(f.championHeats.filter { $0.status == .queued }.count, 4)
        }
    }

    func testAnEarlierVoidedRaceIsNotCountedAgainInTheRebuildWarning() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            try f.raceChampionHeats()
            m.requestBuild()
            m.confirm()
            m.requestBuild()
            XCTAssertEqual(
                m.confirmation?.rebuildWarning,
                "Building again deletes the 4 champion heats that have not run.")
        }
    }

    func testAChampionHeatInProgressBlocksTheButtonWithTheEngineReason() async throws {
        try await withSettingsFixture { f in
            try self.settled(f)
            let m = ChampionModel(engine: f.engine)
            m.requestBuild()
            try f.runFirstChampionHeat()
            XCTAssertEqual(m.buildBlocker, "Finish or unstage the heat in progress first.")
            m.requestBuild()
            XCTAssertNil(m.confirmation)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testWithdrawnFinalistRaisesTheBannerAndLeavesTheHeatsAlone() async throws {
        try await withSettingsFixture { f in
            let first = try f.raceMainCar(1, level: 1, timeUs: 3_000_000)
            try f.raceMainCar(2, level: 1, timeUs: 3_100_000)
            let m = ChampionModel(engine: f.engine)
            XCTAssertNil(m.finalistBanner)
            m.requestBuild()
            let heats = f.championHeats
            try f.engine.withdraw(first)
            let banner = try XCTUnwrap(m.finalistBanner)
            XCTAssertEqual(
                banner.headline,
                "Who should be a finalist changed. The champion race was not changed.")
            XCTAssertEqual(banner.details, ["Now a finalist: #2", "No longer a finalist: #1"])
            XCTAssertEqual(f.championHeats, heats)
        }
    }
}

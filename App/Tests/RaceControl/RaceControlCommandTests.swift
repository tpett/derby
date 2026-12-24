import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlCommandTests: XCTestCase {
    func testRerunHasAReasonWhenNothingHasRacedAndNothingIsInPlay() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(RaceControlCommand.rerun.blocker(m), "No heat to re-run yet.")
        }
    }

    func testRerunWorksWithNoCurrentHeatOnceAHeatIsDone() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            XCTAssertNil(m.current)
            XCTAssertNil(RaceControlCommand.rerun.blocker(m))
            await RaceControlCommand.rerun.perform(m)
            XCTAssertEqual(m.confirmingRerun, f.heats[0].id)
        }
    }

    func testRerunWorksOnTheCurrentHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            XCTAssertNil(RaceControlCommand.rerun.blocker(m))
            await RaceControlCommand.rerun.perform(m)
            XCTAssertEqual(m.current?.status, .staged)
        }
    }

    func testStageNextFollowsTheModelsBlockerAndStagesTheHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertNil(RaceControlCommand.stageNext.blocker(m))
            await RaceControlCommand.stageNext.perform(m)
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(
                RaceControlCommand.stageNext.blocker(m), "Accept or re-run heat 1 first.")
        }
    }

    func testEveryCommandHasATitleForItsTooltipAndButton() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(RaceControlCommand.stageNext.title(m), "Stage heat 1")
            XCTAssertEqual(RaceControlCommand.rerun.title(m), "Re-run heat")
        }
    }
}

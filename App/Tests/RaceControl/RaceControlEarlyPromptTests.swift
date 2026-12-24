import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlEarlyPromptTests: XCTestCase {
    private func stagedWithJumpedRail(_ f: SettingsFixture, _ m: RaceControlModel) async {
        await m.stageNext()
        m.type(["3.1", "", "3.3", "3.4"])
        m.setOutcome(lane: 2, .jumpedRail)
    }

    private func unaccepted(_ f: SettingsFixture) -> [RunSnapshot] {
        f.engine.snapshot.runs.filter { !$0.isAccepted }
    }

    func testAJumpedRailPromptsBeforeAnythingIsAccepted() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            XCTAssertEqual(m.prompts.map(\.confirmLabel), ["Re-run heat"])
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(unaccepted(f).count, 4)
            XCTAssertTrue(f.engine.snapshot.runs.allSatisfy { !$0.isAccepted })
        }
    }

    func testRetryingTheHeatFromThePromptNeedsNoAcceptAndBuildsNoNewHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            m.confirm(try XCTUnwrap(m.prompts.first))
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(f.heats.count, 4)
            XCTAssertTrue(f.engine.snapshot.runs.isEmpty)
            XCTAssertEqual(m.lanes.map(\.time), ["", "", "", ""])
            XCTAssertTrue(m.prompts.isEmpty)
        }
    }

    func testChangingTheOutcomeBackRemovesTheSavedResultAndThePrompt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            m.setOutcome(lane: 2, .finished)
            XCTAssertTrue(unaccepted(f).isEmpty)
            XCTAssertTrue(m.prompts.isEmpty)
            m.setTime(lane: 2, "3.2")
            XCTAssertTrue(unaccepted(f).isEmpty)
        }
    }

    func testChangingToAnotherUnfinishedOutcomeReplacesTheSavedResult() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            m.setOutcome(lane: 2, .disabled)
            XCTAssertEqual(unaccepted(f).count, 4)
            XCTAssertEqual(unaccepted(f).first { $0.lane == 2 }?.outcome, .disabled)
            XCTAssertEqual(m.prompts.map(\.confirmLabel), ["Remove car"])
        }
    }

    func testAnIncompleteDraftSavesNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.setOutcome(lane: 2, .jumpedRail)
            XCTAssertTrue(unaccepted(f).isEmpty)
            XCTAssertTrue(m.prompts.isEmpty)
        }
    }

    func testAcceptingAfterThePromptStillRecordsTheTypedResult() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            m.accept()
            let id = f.heats[0].id
            XCTAssertEqual(f.heat(id)?.status, .done)
            XCTAssertEqual(f.runs(heat: id).map(\.outcome), [.finished, .jumpedRail, .finished, .finished])
            XCTAssertTrue(f.runs(heat: id).allSatisfy(\.isAccepted))
        }
    }

    func testArmingAfterTheDraftWasSavedStillWorksAndKeepsTheResultSaved() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await stagedWithJumpedRail(f, m)
            XCTAssertNil(m.armBlocker)
            await m.arm()
            XCTAssertEqual(m.current?.status, .armed)
            XCTAssertEqual(unaccepted(f).count, 4)
        }
    }

    func testUnstagingDropsTheSavedResult() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await stagedWithJumpedRail(f, m)
            m.unstage()
            XCTAssertNil(m.current)
            XCTAssertTrue(f.engine.snapshot.runs.isEmpty)
        }
    }
}

import DerbyCore
import DerbyEngine
import DerbyTimer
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

    func testArmingKeepsTheDraftLocalAndLeavesNoSavedResultForTheTimerToCollideWith() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await stagedWithJumpedRail(f, m)
            XCTAssertNil(m.armBlocker)
            await m.arm()
            XCTAssertEqual(m.current?.status, .armed)
            XCTAssertTrue(unaccepted(f).isEmpty)
            XCTAssertEqual(m.lanes.map(\.time), ["3.1", "", "3.3", "3.4"])
            XCTAssertEqual(m.lanes[1].outcome, .jumpedRail)
            m.setTime(lane: 1, "3.0")
            XCTAssertTrue(unaccepted(f).isEmpty)
        }
    }

    func testATimerResultReplacesTheDraftAndIsAcceptedAsTheTimersOwn() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await stagedWithJumpedRail(f, m)
            await m.arm()
            await stub.emit(.gateOpened)
            await stub.emit(
                .result(
                    [
                        DerbyTimer.LaneResult(lane: 1, time: 3_300_000, place: nil),
                        DerbyTimer.LaneResult(lane: 2, time: 3_100_000, place: nil),
                        DerbyTimer.LaneResult(lane: 3, time: 3_200_000, place: nil),
                        DerbyTimer.LaneResult(lane: 4, time: 3_400_000, place: nil),
                    ]))
            await waitUntil { m.hasPendingResult }
            m.reconcileTimerResult()
            XCTAssertEqual(m.lanes.map(\.time), ["3.300", "3.100", "3.200", "3.400"])
            XCTAssertEqual(m.lanes.map(\.outcome), [.finished, .finished, .finished, .finished])
            XCTAssertEqual(m.message?.text, "The timer's result replaced the times you typed.")
            m.accept()
            let id = f.heats[0].id
            XCTAssertEqual(f.runs(heat: id).map(\.source), [.timer, .timer, .timer, .timer])
            XCTAssertEqual(f.heat(id)?.status, .done)
        }
    }

    func testACorrectionTypedAfterTheTimerResultSurvivesTheNextReconcile() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            await stub.emit(.gateOpened)
            await stub.emit(
                .result(
                    (1...4).map { DerbyTimer.LaneResult(lane: $0, time: 3_000_000 + $0, place: nil) }))
            await waitUntil { m.hasPendingResult }
            m.reconcileTimerResult()
            m.setTime(lane: 2, "2.5")
            m.reconcileTimerResult()
            XCTAssertEqual(m.lanes[1].time, "2.5")
        }
    }

    func testReopeningAHeatWithASavedDraftShowsItsPromptsAndLetsItBeArmed() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await stagedWithJumpedRail(f, m)
            let reopened = RaceControlModel(engine: f.engine)
            XCTAssertEqual(reopened.prompts.map(\.confirmLabel), ["Re-run heat"])
            XCTAssertNil(reopened.armBlocker)
            await reopened.arm()
            XCTAssertEqual(reopened.lanes.map(\.time), ["3.100", "", "3.300", "3.400"])
            XCTAssertEqual(reopened.lanes[1].outcome, .jumpedRail)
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

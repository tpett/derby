import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlHeatActionTests: XCTestCase {
    private func armed(_ f: SettingsFixture, _ m: RaceControlModel) async throws {
        try await f.attachTimer()
        await m.stageNext()
        await m.arm()
    }

    func testRerunningAnArmedHeatSendsItBackToStaged() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await armed(f, m)
            m.type(["3.1", "", "", ""])
            XCTAssertNil(m.rerunBlocker)
            m.rerunCurrent()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertNil(m.confirmingRerun)
            XCTAssertEqual(m.lanes.map(\.time), ["", "", "", ""])
        }
    }

    func testRerunningAStagedHeatWithASavedResultDiscardsItAndKeepsTheStaging() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            try f.seedPending(heat: id, times: [1: 3_100_000, 2: 3_200_000])
            m.rerunCurrent()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertTrue(f.runs(heat: id).isEmpty)
            XCTAssertEqual(m.lanes.map(\.time), ["", "", "", ""])
        }
    }

    func testAStagedHeatWithNothingToRerunSaysSo() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            XCTAssertEqual(m.rerunBlocker, "Nothing to re-run yet: the heat has no result.")
            m.rerunCurrent()
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertEqual(m.current?.status, .staged)
        }
    }

    func testRerunningACompletedHeatAsksFirstThenBuildsAOneOffWithTheSameCars() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let done = f.heats[0]
            m.rerun(heat: done.id)
            XCTAssertEqual(m.confirmingRerun, done.id)
            XCTAssertEqual(f.heats.count, 4)
            m.confirmRerun()
            XCTAssertNil(m.confirmingRerun)
            let made = try XCTUnwrap(f.heats.first { $0.kind == .oneOff })
            XCTAssertEqual(made.lanes, done.lanes)
            XCTAssertEqual(made.status, .queued)
            XCTAssertEqual(made.stage, done.stage)
            XCTAssertEqual(made.counts, done.counts)
            XCTAssertEqual(m.next?.id, made.id)
        }
    }

    func testDecliningTheRerunChangesNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            m.rerun(heat: f.heats[0].id)
            m.cancelRerun()
            XCTAssertNil(m.confirmingRerun)
            XCTAssertEqual(f.heats.count, 4)
        }
    }

    func testRerunWithNothingInPlayTargetsTheNewestCompletedHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(m.rerunBlocker, "No heat to re-run yet.")
            await m.stageAndAccept()
            await m.stageAndAccept()
            XCTAssertEqual(m.rerunTarget?.id, f.heats[1].id)
            m.rerunCurrent()
            XCTAssertEqual(m.confirmingRerun, f.heats[1].id)
        }
    }

    func testAConfirmationForAHeatThatChangedIsRefusedNotApplied() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let done = f.heats[0].id
            m.rerun(heat: done)
            try f.engine.voidHeat(done)
            m.confirmRerun()
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertNil(f.heats.first { $0.kind == .oneOff })
        }
    }

    func testForceEndNeedsARunningHeatAndATimerThatCanDoIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(m.forceEndBlocker, "No timer is connected.")
            let stub = try await f.attachTimer()
            await m.stageNext()
            XCTAssertEqual(m.forceEndBlocker, "Force end works on a running heat.")
            await m.arm()
            await stub.emit(.gateOpened)
            await waitUntil { m.current?.status == .running }
            XCTAssertNil(m.forceEndBlocker)
            await m.forceEnd()
            let calls = await stub.calls
            XCTAssertEqual(calls.last, "forceEnd")
        }
    }

    func testForceEndIsDisabledWhenTheDriverCannotDoIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.engine.attachTimer(ArmFailingTimer(), scheduler: ManualScheduler())
            XCTAssertEqual(m.forceEndBlocker, "This timer cannot end a heat early.")
        }
    }

    func testTheNoResultPromptOffersKeepWaitingEnterByHandAndRerun() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let scheduler = ManualScheduler()
            let stub = try await f.attachTimer(StubTimer(), scheduler: scheduler)
            await m.stageNext()
            await m.arm()
            await stub.emit(.gateOpened)
            await waitUntil { m.current?.status == .running }
            XCTAssertEqual(m.banner.kind, .running)
            await scheduler.advance(seconds: 30)
            XCTAssertEqual(m.banner.kind, .noResult)

            m.keepWaiting()
            XCTAssertEqual(m.banner.kind, .running)
            XCTAssertEqual(scheduler.pendingDelays, [30])

            await scheduler.advance(seconds: 30)
            XCTAssertEqual(m.banner.kind, .noResult)
            m.enterByHand()
            XCTAssertEqual(m.banner.kind, .running)
            XCTAssertEqual(m.focusLane, 1)
            m.type(["3.1", "3.2", "3.3", "3.4"])
            m.accept()
            XCTAssertEqual(f.heats[0].status, .done)
        }
    }

    func testRerunFromTheNoResultPromptReturnsTheHeatToStaged() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let scheduler = ManualScheduler()
            let stub = try await f.attachTimer(StubTimer(), scheduler: scheduler)
            await m.stageNext()
            await m.arm()
            await stub.emit(.gateOpened)
            await waitUntil { m.current?.status == .running }
            await scheduler.advance(seconds: 30)
            m.rerunCurrent()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(m.banner.kind, .arm)
        }
    }

    func testDisconnectedTimerIsFlaggedWithoutChangingTheHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            await stub.emit(.disconnected(reason: "cable"))
            await waitUntil { m.timerIndicator.isProblem }
            XCTAssertEqual(m.banner.kind, .waiting)
            XCTAssertEqual(m.current?.status, .armed)
        }
    }

    func testAResultFromTheTimerAppearsInTheLanesWithoutAnyReload() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            await stub.emit(.gateOpened)
            await stub.emit(
                .result(
                    [
                        DerbyTimer.LaneResult(lane: 1, time: 3_300_000, place: nil),
                        DerbyTimer.LaneResult(lane: 2, time: 3_100_000, place: nil),
                        DerbyTimer.LaneResult(lane: 3, time: nil, place: nil),
                        DerbyTimer.LaneResult(lane: 4, time: 3_200_000, place: nil),
                    ]))
            await waitUntil { m.hasPendingResult }
            XCTAssertEqual(m.lanes.map(\.time), ["3.300", "3.100", "", "3.200"])
            XCTAssertEqual(m.lanes.map(\.place), [3, 1, nil, 2])
            XCTAssertEqual(m.banner.kind, .review)
            XCTAssertNotNil(m.acceptBlocker)
        }
    }

    func testEnterByHandIsAlwaysAvailableOnAHeatInPlayAndFocusesTheFirstTimeField() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(m.enterByHandBlocker, "No heat is staged.")
            await m.stageNext()
            XCTAssertNil(m.enterByHandBlocker)
            m.enterByHand()
            XCTAssertEqual(m.focusLane, 1)
            XCTAssertEqual(m.banner.kind, .arm)
        }
    }

    func testEnterByHandSkipsAWithdrawnCarsLane() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel(cars: 5)
            try f.engine.withdraw(try XCTUnwrap(f.heats[0].lanes[0]))
            await m.stageNext()
            m.enterByHand()
            XCTAssertEqual(m.focusLane, 2)
        }
    }

    func testAcceptCannotFinishTheHeatWhileArmingIsStillInFlight() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let latch = Latch()
            try await f.attachTimer(StubTimer(resetLatch: latch))
            await m.stageNext()
            m.type(["3.1", "3.2", "3.3", "3.4"])
            let arming = Task { await m.arm() }
            await latch.waitUntilEntered()
            XCTAssertTrue(m.isBusy)
            let busy = "Wait for the timer to finish arming."
            XCTAssertEqual(m.acceptBlocker, busy)
            XCTAssertEqual(m.unstageBlocker, busy)
            XCTAssertEqual(m.disarmBlocker, busy)
            XCTAssertEqual(m.swapAvailability(for: try XCTUnwrap(m.current)), busy)
            XCTAssertEqual(m.banner.kind, .review)
            m.accept()
            m.unstage()
            m.beginSwap(heat: try XCTUnwrap(m.current).id)
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertNil(m.swapHeat)
            XCTAssertTrue(f.runs(heat: f.heats[0].id).isEmpty)
            await latch.release()
            await arming.value
            XCTAssertEqual(m.current?.status, .armed)
            XCTAssertFalse(m.isBusy)
            XCTAssertNil(m.acceptBlocker)
        }
    }

    func testTypingWhileArmingIsInFlightWritesNoSavedResultSoArmingCompletes() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let latch = Latch()
            try await f.attachTimer(StubTimer(resetLatch: latch))
            await m.stageNext()
            let arming = Task { await m.arm() }
            await latch.waitUntilEntered()
            m.type(["3.1", "3.2", "3.3", "3.4"])
            m.setOutcome(lane: 2, .jumpedRail)
            XCTAssertTrue(f.runs(heat: f.heats[0].id).isEmpty)
            await latch.release()
            await arming.value
            XCTAssertEqual(m.current?.status, .armed)
        }
    }
}

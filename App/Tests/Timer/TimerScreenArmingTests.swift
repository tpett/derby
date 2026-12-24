import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerScreenArmingTests: XCTestCase {
    private func suspendedRig(_ f: SettingsFixture) async throws -> (TimerHub, TimerScreenModel, Latch) {
        let latch = Latch()
        let stub = StubTimer(resetLatch: latch)
        let hub = makeHub(f) { _ in stub }
        let model = makeModel(hub)
        try await hub.select(.simulator)
        return (hub, model, latch)
    }

    func testSimulateRunNeedsTheSimulatorAndAnActiveTestRun() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            let model = makeModel(hub)
            XCTAssertFalse(model.canSimulateRun)
            try await hub.select(.simulator)
            XCTAssertTrue(model.canSimulateRun)
            XCTAssertNotNil(model.simulateRunDisabledReason)
            await model.startTestRun()
            XCTAssertNil(model.simulateRunDisabledReason)
        }
    }

    func testAnotherTimerNeverOffersSimulateRun() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f) { _ in StubTimer() }
            try await hub.select(.simulator)
            XCTAssertFalse(makeModel(hub).canSimulateRun)
        }
    }

    func testSimulateRunFillsEveryLaneOfTheTestRun() async throws {
        for count in 2...4 {
            try await withSettingsFixture { f in
                try f.engine.updateSettings { $0.laneCount = count }
                let hub = makeHub(f)
                let model = makeModel(hub)
                try await hub.select(.simulator)
                await model.startTestRun()
                await model.simulateRun()
                await waitUntil { !f.engine.timerState.testRunResults.isEmpty }
                XCTAssertNil(model.error)
                XCTAssertEqual(model.testRunRows.count, count)
                for row in model.testRunRows {
                    XCTAssertNotNil(
                        row.timeText.wholeMatch(of: /\d+\.\d{3}/), "\(row.label): \(row.timeText)")
                }
                XCTAssertEqual(f.engine.snapshot.schedule.heats.count, 0)
            }
        }
    }

    func testSimulateRunBeforeATestRunShowsAMessage() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.simulateRun()
            XCTAssertNotNil(model.error)
            XCTAssertTrue(f.engine.timerState.testRunResults.isEmpty)
        }
    }

    func testStopWhileArmingCancelsTheStart() async throws {
        try await withSettingsFixture { f in
            let (_, model, latch) = try await suspendedRig(f)
            let task = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            XCTAssertTrue(model.isStartingTestRun)
            model.stopTestRun()
            XCTAssertFalse(model.isStartingTestRun)
            await latch.release()
            await task.value
            XCTAssertFalse(model.isTestRunActive)
            XCTAssertFalse(f.engine.timerState.testRunActive)
            XCTAssertNil(model.error)
        }
    }

    func testStopIsOfferedWhileArmingIsInFlight() async throws {
        try await withSettingsFixture { f in
            let (_, model, latch) = try await suspendedRig(f)
            XCTAssertFalse(model.canStopTestRun)
            let task = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            XCTAssertTrue(model.canStopTestRun)
            XCTAssertNotNil(model.testRunDisabledReason)
            model.stopTestRun()
            await latch.release()
            await task.value
            XCTAssertFalse(model.canStopTestRun)
        }
    }

    func testLeavingTheScreenWhileArmingLeavesNoTestRun() async throws {
        try await withSettingsFixture { f in
            let (_, model, latch) = try await suspendedRig(f)
            let task = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            model.leave()
            await latch.release()
            await task.value
            XCTAssertFalse(f.engine.timerState.testRunActive)
            XCTAssertEqual(model.connectionTest, .idle)
        }
    }

    func testARestartIsRefusedUntilTheStoppedStartFinishesThenWorks() async throws {
        try await withSettingsFixture { f in
            let (_, model, latch) = try await suspendedRig(f)
            let first = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            model.stopTestRun()
            XCTAssertNil(model.beginTestRun())
            await latch.release()
            await first.value
            XCTAssertFalse(model.isTestRunActive)
            let second = try XCTUnwrap(model.beginTestRun())
            await second.value
            XCTAssertTrue(model.isTestRunActive)
            XCTAssertFalse(model.isStartingTestRun)
        }
    }

    func testASecondStartWhileOneIsArmingIsIgnored() async throws {
        try await withSettingsFixture { f in
            let (_, model, latch) = try await suspendedRig(f)
            let first = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            XCTAssertNil(model.beginTestRun())
            await latch.release()
            await first.value
            XCTAssertTrue(model.isTestRunActive)
        }
    }

    func testSwitchingAndTestConnectionAreRefusedWhileAnArmIsInFlight() async throws {
        try await withSettingsFixture { f in
            let (hub, model, latch) = try await suspendedRig(f)
            let task = try XCTUnwrap(model.beginTestRun())
            await latch.waitUntilEntered()
            XCTAssertTrue(f.engine.timerCommandInFlight)
            let reason = try XCTUnwrap(hub.switchBlockedReason)
            XCTAssertEqual(model.testConnectionDisabledReason, reason)
            do {
                try await hub.select(.manual)
                XCTFail("expected the switch to be blocked")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .blocked(reason))
            }
            await model.testConnection()
            XCTAssertEqual(model.connectionTest, .idle)
            XCTAssertEqual(hub.choice, .simulator)
            await latch.release()
            await task.value
            XCTAssertNil(hub.switchBlockedReason)
        }
    }
}

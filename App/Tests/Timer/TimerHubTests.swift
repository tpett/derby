import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerHubTests: XCTestCase {
    func testNoTimerIsAttachedAtFirst() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            XCTAssertEqual(hub.choice, .manual)
            XCTAssertFalse(hub.isSimulatorActive)
            XCTAssertEqual(f.engine.timerState.connection, .detached)
        }
    }

    func testChoosingTheSimulatorConnectsItAndMarksTheSimulatorActive() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            try await hub.select(.simulator)
            XCTAssertEqual(hub.choice, .simulator)
            XCTAssertTrue(hub.isSimulatorActive)
            await waitUntil { f.engine.timerState.connection == .connected(model: "Simulator") }
        }
    }

    func testChoosingNoTimerDetachesAndClearsTheSimulatorLabel() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            try await hub.select(.simulator)
            try await hub.select(.manual)
            XCTAssertEqual(hub.choice, .manual)
            XCTAssertFalse(hub.isSimulatorActive)
            XCTAssertEqual(f.engine.timerState.connection, .detached)
        }
    }

    func testTheSimulatorLabelGoesAwayWhenTheEngineDropsTheTimer() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            try await hub.select(.simulator)
            await f.engine.detachTimer()
            XCTAssertFalse(hub.isSimulatorActive)
        }
    }

    func testSwitchingIsBlockedOnlyWhileAHeatIsArmedOrRunning() async throws {
        for status in HeatStatus.allCases {
            try await withSettingsFixture { f in
                try f.addHeat(status: status)
                let hub = makeHub(f)
                let blocked = status == .armed || status == .running
                XCTAssertEqual(hub.switchBlockedReason != nil, blocked, "\(status)")
                do {
                    try await hub.select(.simulator)
                    XCTAssertFalse(blocked, "\(status)")
                    XCTAssertEqual(hub.choice, .simulator)
                } catch let error as TimerSwitchError {
                    XCTAssertTrue(blocked, "\(status)")
                    XCTAssertEqual(error, .blocked(hub.switchBlockedReason ?? ""))
                    XCTAssertEqual(hub.choice, .manual)
                    XCTAssertEqual(f.engine.timerState.connection, .detached)
                }
            }
        }
    }

    func testABlockedSwitchLeavesTheAttachedTimerAlone() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            try await hub.select(.simulator)
            try f.addHeat(status: .running)
            do {
                try await hub.select(.manual)
                XCTFail("expected the switch to be blocked")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .blocked(hub.switchBlockedReason ?? ""))
            }
            XCTAssertEqual(hub.choice, .simulator)
            XCTAssertNotEqual(f.engine.timerState.connection, .detached)
        }
    }

    func testTheBlockedReasonNamesTheHeat() async throws {
        try await withSettingsFixture { f in
            try f.addHeat(status: .armed, sequence: 7)
            let reason = try XCTUnwrap(makeHub(f).switchBlockedReason)
            XCTAssertTrue(reason.contains("Heat 7"), reason)
            XCTAssertTrue(reason.contains("Armed"), reason)
        }
    }

    func testAFailedConnectLeavesNoTimerChosen() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f) { _ in StubTimer(connectError: StubTimerFailure()) }
            do {
                try await hub.select(.simulator)
                XCTFail("expected the connect to fail")
            } catch TimerSwitchError.engine(let inner) {
                guard case .timerCommandFailed = inner else { return XCTFail("\(inner)") }
            }
            XCTAssertEqual(hub.choice, .manual)
            XCTAssertFalse(hub.isSimulatorActive)
        }
    }

    func testChoosingTheCurrentTimerAgainKeepsItsSession() async throws {
        try await withSettingsFixture { f in
            var made = 0
            let hub = makeHub(f) { _ in
                made += 1
                return SimulatorTimer()
            }
            try await hub.select(.simulator)
            try await hub.select(.simulator)
            XCTAssertEqual(made, 1)
        }
    }

    func testReattachingOpensANewSessionForTheSameChoice() async throws {
        try await withSettingsFixture { f in
            var made = 0
            let hub = makeHub(f) { _ in
                made += 1
                return SimulatorTimer()
            }
            try await hub.select(.simulator)
            try await hub.reattach()
            XCTAssertEqual(made, 2)
            XCTAssertEqual(hub.choice, .simulator)
        }
    }

    func testReattachingWithNoTimerChosenIsRefused() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            do {
                try await hub.reattach()
                XCTFail("expected a refusal")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .noTimerChosen)
            }
        }
    }

    func testASecondSwitchWhileOneIsConnectingIsRefused() async throws {
        try await withSettingsFixture { f in
            let latch = Latch()
            let stub = StubTimer(latch: latch)
            let hub = makeHub(f) { _ in stub }
            let first = Task { @MainActor in try await hub.select(.simulator) }
            await latch.waitUntilEntered()
            XCTAssertTrue(hub.isSwitching)
            do {
                try await hub.select(.manual)
                XCTFail("expected a refusal")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .busy)
            }
            await latch.release()
            try await first.value
            XCTAssertFalse(hub.isSwitching)
            XCTAssertEqual(hub.choice, .simulator)
        }
    }

    func testAChoiceWithNoAdapterIsRefused() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f) { _ in nil }
            do {
                try await hub.select(.simulator)
                XCTFail("expected a refusal")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .unavailable)
            }
            XCTAssertEqual(hub.choice, .manual)
        }
    }

    func testShuttingDownDetachesTheTimer() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            try await hub.select(.simulator)
            await hub.detach()
            XCTAssertEqual(hub.choice, .manual)
            XCTAssertEqual(f.engine.timerState.connection, .detached)
        }
    }
}

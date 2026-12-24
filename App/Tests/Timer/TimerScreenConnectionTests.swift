import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerScreenConnectionTests: XCTestCase {
    func testTestConnectionNeedsATimer() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            XCTAssertNotNil(model.testConnectionDisabledReason)
            await model.testConnection()
            XCTAssertEqual(model.connectionTest, .idle)
        }
    }

    func testTestConnectionReportsWhatArrivesWithinFiveSeconds() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let source = StubSource()
            let hub = makeHub(f, scheduler: scheduler) { _ in source.make() }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            let stub = try XCTUnwrap(source.latest)
            XCTAssertEqual(model.connectionTest, .running)
            XCTAssertEqual(scheduler.pendingDelays, [5])
            await stub.emit(.raw(direction: .inbound, bytes: Data([1, 2, 3])))
            await stub.emit(.raw(direction: .outbound, bytes: Data([9, 9])))
            await stub.emit(.connected(model: "Scripted"))
            await waitUntil { f.engine.timerState.connection == .connected(model: "Scripted") }
            await scheduler.advance(seconds: 5)
            XCTAssertEqual(
                model.connectionTest,
                .finished(ConnectionTestReport(link: .connected(model: "Scripted"), bytesReceived: 3)))
        }
    }

    func testAQuietTimerReportsNothingArrived() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let hub = makeHub(f, scheduler: scheduler)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            await waitUntil { f.engine.timerState.connection == .connected(model: "Simulator") }
            await scheduler.advance(seconds: 5)
            guard case .finished(let report) = model.connectionTest else {
                return XCTFail("expected a report, got \(model.connectionTest)")
            }
            XCTAssertEqual(report.bytesReceived, 0)
            XCTAssertEqual(report.summary, "Connected to Simulator. Nothing arrived in 5 seconds.")
        }
    }

    func testOnlyBytesAfterTheTestStartedCount() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(40)
            let scheduler = ManualScheduler()
            let hub = makeHub(f, scheduler: scheduler)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            await scheduler.advance(seconds: 5)
            guard case .finished(let report) = model.connectionTest else {
                return XCTFail("expected a report")
            }
            XCTAssertEqual(report.bytesReceived, 0)
        }
    }

    func testAConnectFailureIsReportedWithoutWaiting() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            var attempts = 0
            let hub = makeHub(f, scheduler: scheduler) { _ in
                attempts += 1
                return attempts == 1 ? StubTimer() : StubTimer(connectError: StubTimerFailure())
            }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            XCTAssertEqual(
                model.connectionTest,
                .finished(ConnectionTestReport(link: .failed("The timer did not respond."), bytesReceived: 0)))
            XCTAssertEqual(scheduler.pendingDelays, [])
            XCTAssertEqual(hub.choice, .manual)
        }
    }

    func testADisconnectDuringTheWindowIsReported() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let source = StubSource()
            let hub = makeHub(f, scheduler: scheduler) { _ in source.make() }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            let stub = try XCTUnwrap(source.latest)
            await stub.failConnects(with: StubTimerFailure())
            await stub.emit(.disconnected(reason: "Cable pulled"))
            await waitUntil { f.engine.timerState.connection == .disconnected(reason: "Cable pulled") }
            await scheduler.advance(seconds: 5)
            XCTAssertEqual(
                model.connectionTest,
                .finished(
                    ConnectionTestReport(link: .disconnected(reason: "Cable pulled"), bytesReceived: 0)))
        }
    }

    func testASecondTestWhileOneRunsAndSwitchingDuringItAreBlocked() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            var made = 0
            let hub = makeHub(f, scheduler: scheduler) { _ in
                made += 1
                return SimulatorTimer()
            }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            XCTAssertNotNil(model.testConnectionDisabledReason)
            XCTAssertNotNil(model.switchDisabledReason)
            await model.testConnection()
            XCTAssertEqual(made, 2)
            XCTAssertEqual(scheduler.pendingDelays, [5])
            await model.select(.manual)
            XCTAssertEqual(hub.choice, .simulator)
        }
    }

    func testTestConnectionIsBlockedWhileAHeatIsArmed() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            try f.addHeat(status: .armed)
            XCTAssertEqual(model.testConnectionDisabledReason, hub.switchBlockedReason)
            await model.testConnection()
            XCTAssertEqual(model.connectionTest, .idle)
        }
    }

    func testLeavingTheScreenCancelsTheWindow() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let hub = makeHub(f, scheduler: scheduler)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.testConnection()
            model.cancelConnectionTest()
            XCTAssertEqual(model.connectionTest, .idle)
            XCTAssertEqual(scheduler.pendingDelays, [])
            await scheduler.advance(seconds: 10)
            XCTAssertEqual(model.connectionTest, .idle)
        }
    }

    func testSelectingATimerShowsAMessageWhenBlocked() async throws {
        try await withSettingsFixture { f in
            try f.addHeat(status: .running, sequence: 2)
            let model = makeModel(makeHub(f))
            await model.select(.simulator)
            XCTAssertTrue(try XCTUnwrap(model.error).contains("Heat 2"))
            XCTAssertEqual(model.choice, .manual)
        }
    }

    func testReportSummaries() {
        let cases: [(ConnectionTestReport.Link, Int, String)] = [
            (.connected(model: nil), 0, "Connected. Nothing arrived in 5 seconds."),
            (.connected(model: "X1"), 1, "Connected to X1. 1 byte arrived in 5 seconds."),
            (.connected(model: "X1"), 12, "Connected to X1. 12 bytes arrived in 5 seconds."),
            (.disconnected(reason: "Cable pulled"), 0, "The timer disconnected: Cable pulled."),
            (.disconnected(reason: nil), 0, "The timer disconnected."),
            (.notConnected, 0, "No timer is connected."),
            (.failed("The timer did not respond."), 0, "The timer did not respond."),
        ]
        for (link, bytes, text) in cases {
            XCTAssertEqual(ConnectionTestReport(link: link, bytesReceived: bytes).summary, text)
        }
    }
}

import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerScreenSettingsTests: XCTestCase {
    func testTheMappingStartsAsTheIdentityForEveryLaneCount() async throws {
        for count in 2...4 {
            try await withSettingsFixture { f in
                try f.engine.updateSettings { $0.laneCount = count }
                let model = makeModel(makeHub(f))
                XCTAssertEqual(model.mappingRows.map(\.lane), Array(1...count))
                XCTAssertEqual(model.mappingRows.map(\.sensor), Array(1...count))
            }
        }
    }

    func testChoosingASensorInUseSwapsTheTwoLanes() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            model.assign(sensor: 3, toLane: 1)
            XCTAssertEqual(model.mappingRows.map(\.sensor), [3, 2, 1, 4])
            XCTAssertNil(model.error)
            XCTAssertEqual(try f.engine.timerSettings().laneMapping(laneCount: 4).sensors, [3, 2, 1, 4])
        }
    }

    func testEachSensorIsOfferedToEveryLane() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            XCTAssertTrue(model.sensorChoices.contains(8))
            model.assign(sensor: 8, toLane: 2)
            XCTAssertEqual(model.mappingRows.map(\.sensor), [1, 8, 3, 4])
            XCTAssertEqual(Set(model.mappingRows.map(\.sensor)).count, 4)
        }
    }

    func testAnImpossibleSensorShowsAMessageAndChangesNothing() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            model.assign(sensor: 0, toLane: 1)
            XCTAssertEqual(model.error, "The timer settings are not valid.")
            XCTAssertEqual(model.mappingRows.map(\.sensor), [1, 2, 3, 4])
        }
    }

    func testReversingLaneOrderIsStoredAndOnlyPreviewsNowRacing() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            XCTAssertFalse(model.reverseLaneOrder)
            model.setReverseLaneOrder(true)
            XCTAssertTrue(model.reverseLaneOrder)
            XCTAssertTrue(f.engine.snapshot.reverseLaneOrder)
            XCTAssertEqual(model.laneOrderPreview, "Now Racing lists lanes 4, 3, 2, 1.")
            XCTAssertEqual(model.mappingRows.map(\.lane), [1, 2, 3, 4])
            model.setReverseLaneOrder(false)
            XCTAssertFalse(f.engine.snapshot.reverseLaneOrder)
        }
    }

    func testTestRunNeedsATimerAndNoHeatInPlay() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            let model = makeModel(hub)
            XCTAssertNotNil(model.testRunDisabledReason)
            try await hub.select(.simulator)
            XCTAssertNil(model.testRunDisabledReason)
            try f.addHeat(status: .running)
            XCTAssertNotNil(model.testRunDisabledReason)
            await model.startTestRun()
            XCTAssertFalse(model.isTestRunActive)
        }
    }

    func testTestRunShowsRawLaneTimesThroughTheMapping() async throws {
        try await withSettingsFixture { f in
            let stub = StubTimer()
            let hub = makeHub(f) { _ in stub }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            model.assign(sensor: 3, toLane: 1)
            await model.startTestRun()
            XCTAssertTrue(model.isTestRunActive)
            XCTAssertEqual(model.testRunRows.map(\.timeText), Array(repeating: "Waiting", count: 4))
            await stub.emit(
                .result([
                    DerbyTimer.LaneResult(lane: 3, time: 3_012_000, place: 1),
                    DerbyTimer.LaneResult(lane: 2, time: 3_500_000, place: 2),
                ]))
            await waitUntil { !f.engine.timerState.testRunResults.isEmpty }
            XCTAssertEqual(model.testRunRows.map(\.timeText), ["3.012", "3.500", "Waiting", "Waiting"])
            let calls = await stub.calls
            XCTAssertEqual(Array(calls.suffix(2)), ["reset", "arm"])
        }
    }

    func testTestRunSavesNothingToAHeat() async throws {
        try await withSettingsFixture { f in
            let sim = SimulatorTimer()
            let hub = makeHub(f) { _ in sim }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            let audits = try f.auditCount()
            await model.startTestRun()
            try await sim.runHeat()
            await waitUntil { !f.engine.timerState.testRunResults.isEmpty }
            XCTAssertEqual(try f.auditCount(), audits)
            XCTAssertEqual(f.engine.snapshot.schedule.heats.count, 0)
        }
    }

    func testStoppingTheTestRunClearsItsRows() async throws {
        try await withSettingsFixture { f in
            let hub = makeHub(f)
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await model.startTestRun()
            model.stopTestRun()
            XCTAssertFalse(model.isTestRunActive)
            XCTAssertEqual(model.testRunRows.map(\.timeText), Array(repeating: "Waiting", count: 4))
        }
    }

    func testTheTimerNoticesReadAsPlainSentencesAndClear() async throws {
        try await withSettingsFixture { f in
            let stub = StubTimer()
            let hub = makeHub(f) { _ in stub }
            let model = makeModel(hub)
            try await hub.select(.simulator)
            await stub.emit(.result([DerbyTimer.LaneResult(lane: 1, time: 3_000_000, place: 1)]))
            await waitUntil { !f.engine.timerState.notices.isEmpty }
            XCTAssertFalse(model.notices.isEmpty)
            XCTAssertTrue(model.notices.allSatisfy { !$0.text.isEmpty })
            model.clearNotices()
            XCTAssertTrue(model.notices.isEmpty)
        }
    }

    func testDetectedPortsAreListedButNoSerialDriverIsOffered() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f), ports: FixedPorts(names: ["/dev/cu.usbserial-1"]))
            XCTAssertEqual(model.detectedPorts, ["/dev/cu.usbserial-1"])
            XCTAssertNotNil(model.serialUnavailableReason)
        }
    }
}

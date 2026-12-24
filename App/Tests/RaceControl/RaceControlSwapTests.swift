import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlSwapTests: XCTestCase {
    func testSwappingAStagedLineupBreaksTheLaneRotationSoItAsksBeforeApplying() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            m.beginSwap(heat: id)
            XCTAssertEqual(m.swapBlocker, "Pick two lanes to swap.")
            m.toggleSwapLane(1)
            m.toggleSwapLane(3)
            XCTAssertNil(m.swapBlocker)
            m.confirmSwap()
            XCTAssertFalse(m.swapWarningLines.isEmpty)
            XCTAssertEqual(f.heat(id)?.lanes, before)
            m.confirmSwapWarnings()
            XCTAssertNil(m.swapHeat)
            XCTAssertEqual(f.heat(id)?.lanes, [before[2], before[1], before[0], before[3]])
            XCTAssertEqual(m.message?.isError, false)
        }
    }

    func testDecliningTheWarningsLeavesTheLineupAlone() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(3)
            m.confirmSwap()
            m.declineSwapWarnings()
            XCTAssertTrue(m.swapWarningLines.isEmpty)
            XCTAssertEqual(f.heat(id)?.lanes, before)
        }
    }

    func testAThirdPickStartsOverAndPickingALaneAgainDeselectsIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.beginSwap(heat: try XCTUnwrap(m.current).id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.toggleSwapLane(4)
            XCTAssertEqual(m.swapSelection, [4])
            m.toggleSwapLane(4)
            XCTAssertEqual(m.swapSelection, [])
        }
    }

    func testSwappingIsRefusedOnceTheHeatIsArmed() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            m.beginSwap(heat: try XCTUnwrap(m.current).id)
            XCTAssertNil(m.swapHeat)
            XCTAssertEqual(m.message?.text, "Disarm the heat before swapping lanes.")
            XCTAssertEqual(m.swapAvailability(for: try XCTUnwrap(m.current)), "Disarm the heat before swapping lanes.")
        }
    }

    func testSwappingIsRefusedWhileASavedResultIsWaiting() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            try f.seedPending(heat: id, times: [1: 3_100_000])
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.confirmSwap()
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertEqual(f.heat(id)?.lanes, before)
        }
    }

    func testSwappingAfterARunMovesTheTimesAndFlagsTheCarThatNeedsAMakeUp() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            for heat in f.heats { try f.engine.skipHeat(heat.id) }
            let a = f.entryID(number: 1)
            let b = f.entryID(number: 2)
            let second = try f.engine.addOneOffHeat(lanes: [nil, a, nil, nil], counts: true)
            let first = try f.engine.addOneOffHeat(lanes: [a, b, nil, nil], counts: true)
            XCTAssertEqual(m.next?.id, first)
            await m.stageNext()
            m.type(["3.1", "3.2", "", ""])
            m.accept()
            await m.stageNext()
            XCTAssertEqual(m.current?.id, second)
            m.type(["", "3.5", "", ""])
            m.accept()

            m.beginSwap(heat: first)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.confirmSwap()
            XCTAssertEqual(f.runs(heat: first).first { $0.lane == 1 }?.entry, b)
            XCTAssertEqual(m.makeUpNeeds.map(\.entry), [a])
            XCTAssertEqual(m.makeUpNeeds.first?.lanes, [1])
            XCTAssertTrue(m.makeUpNeeds[0].text.contains("lane 1"), m.makeUpNeeds[0].text)

            let before = f.heats.count
            m.scheduleMakeUp(for: a)
            XCTAssertGreaterThan(f.heats.count, before)
            XCTAssertTrue(m.makeUpNeeds.isEmpty)
            XCTAssertTrue(f.heats.contains { $0.counts && $0.status == .queued && $0.lanes.first == a })
        }
    }

    func testSwapOnlyAppliesToTheHeatItWasOpenedFor() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.cancelSwap()
            XCTAssertNil(m.swapHeat)
            XCTAssertEqual(m.swapSelection, [])
            m.confirmSwap()
            XCTAssertEqual(f.heat(id)?.lanes, before)
        }
    }
}

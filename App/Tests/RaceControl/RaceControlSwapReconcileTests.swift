import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlSwapReconcileTests: XCTestCase {
    private func swapStaged(_ m: RaceControlModel, _ a: Int, _ b: Int) throws {
        m.beginSwap(heat: try XCTUnwrap(m.current).id)
        m.toggleSwapLane(a)
        m.toggleSwapLane(b)
        m.confirmSwap()
        if m.pendingSwap != nil { m.confirmSwapWarnings() }
    }

    func testTypedTimesFollowTheirCarsThroughAStagedSwap() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            m.type(["3.1", "3.2", "3.3", "3.4"])
            try swapStaged(m, 1, 3)
            XCTAssertNil(m.swapHeat)
            XCTAssertEqual(m.lanes.map(\.time), ["3.3", "3.2", "3.1", "3.4"])
            m.accept()
            let runs = f.runs(heat: id)
            func time(of car: EntryID?) -> Int? { runs.first { $0.entry == car }?.timeUs }
            XCTAssertEqual(time(of: before[0]), 3_100_000)
            XCTAssertEqual(time(of: before[1]), 3_200_000)
            XCTAssertEqual(time(of: before[2]), 3_300_000)
            XCTAssertEqual(time(of: before[3]), 3_400_000)
        }
    }

    func testOutcomesFollowTheirCarsToo() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.1", "", "3.3", "3.4"])
            m.setOutcome(lane: 2, .dnf)
            try swapStaged(m, 2, 4)
            XCTAssertEqual(m.lanes.map(\.outcome), [.finished, .finished, .finished, .dnf])
            XCTAssertEqual(m.lanes.map(\.time), ["3.1", "3.4", "3.3", ""])
        }
    }

    func testASavedJumpedRailResultSurvivesTheSwapAndFollowsTheCar() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            let before = try XCTUnwrap(f.heat(id)).lanes
            m.type(["3.1", "", "3.3", "3.4"])
            m.setOutcome(lane: 2, .jumpedRail)
            XCTAssertEqual(f.runs(heat: id).count, 4)
            try swapStaged(m, 2, 3)
            let saved = f.runs(heat: id)
            XCTAssertEqual(saved.count, 4)
            XCTAssertEqual(saved.first { $0.entry == before[1] }?.outcome, .jumpedRail)
            XCTAssertEqual(saved.first { $0.entry == before[1] }?.lane, 3)
            XCTAssertEqual(m.prompts.count, 1)
        }
    }

    func testDecliningTheSwapWarningsKeepsTheDraftsAndTheSavedResult() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            m.type(["3.1", "", "3.3", "3.4"])
            m.setOutcome(lane: 2, .jumpedRail)
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(3)
            m.confirmSwap()
            m.declineSwapWarnings()
            XCTAssertEqual(m.lanes.map(\.time), ["3.1", "", "3.3", "3.4"])
            XCTAssertEqual(f.runs(heat: id).count, 4)
        }
    }

    func testAnOpenEditorOfAnotherHeatIsClosedBySwappingThatHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditTime(lane: 1, "2.0")
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.confirmSwap()
            XCTAssertNil(m.editingHeat)
            XCTAssertTrue(m.editDrafts.isEmpty)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 1 }?.timeUs, 3_100_000)
        }
    }

    func testSwappingAnotherHeatLeavesTheTypedTimesAlone() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let done = f.heats[0].id
            await m.stageNext()
            m.type(["3.1", "3.2", "", ""])
            m.beginSwap(heat: done)
            m.toggleSwapLane(1)
            m.toggleSwapLane(2)
            m.confirmSwap()
            XCTAssertEqual(m.lanes.map(\.time), ["3.1", "3.2", "", ""])
        }
    }
}

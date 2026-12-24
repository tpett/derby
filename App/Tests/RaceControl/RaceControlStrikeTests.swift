import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlStrikeTests: XCTestCase {
    private func strikes(_ f: SettingsFixture, lane: Int = 2) throws -> Int {
        let car = try XCTUnwrap(f.heats[0].lanes[lane - 1])
        return try XCTUnwrap(f.store.loadEntryRecords().first { $0.id == car.rawValue })
            .discardedJumpedRails
    }

    private func draft(_ m: RaceControlModel) async {
        await m.stageNext()
        m.type(["3.1", "", "3.3", "3.4"])
        m.setOutcome(lane: 2, .jumpedRail)
    }

    func testPickingAJumpedRailThenChangingItBackCostsTheCarNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await draft(m)
            m.setOutcome(lane: 2, .finished)
            XCTAssertEqual(try strikes(f), 0)
        }
    }

    func testSwappingWithADraftCostsTheCarNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await draft(m)
            let id = try XCTUnwrap(m.current).id
            m.beginSwap(heat: id)
            m.toggleSwapLane(1)
            m.toggleSwapLane(3)
            m.confirmSwap()
            m.confirmSwapWarnings()
            let car = try XCTUnwrap(f.heats[0].lanes.compactMap { $0 }.first)
            XCTAssertEqual(
                try f.store.loadEntryRecords().map(\.discardedJumpedRails).reduce(0, +), 0, "\(car)")
        }
    }

    func testArmingWithADraftCostsTheCarNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await draft(m)
            await m.arm()
            XCTAssertEqual(try strikes(f), 0)
        }
    }

    func testUnstagingWithADraftCostsTheCarNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await draft(m)
            m.unstage()
            XCTAssertEqual(try strikes(f), 0)
        }
    }

    func testARealRetryFromThePromptStillCountsTheJumpedRail() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await draft(m)
            m.confirm(try XCTUnwrap(m.prompts.first))
            XCTAssertEqual(try strikes(f), 1)
        }
    }

    func testReRunningAnAttemptStillCountsTheJumpedRail() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await draft(m)
            m.rerunCurrent()
            XCTAssertEqual(try strikes(f), 1)
        }
    }
}

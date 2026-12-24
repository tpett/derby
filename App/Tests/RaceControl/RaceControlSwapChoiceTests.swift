import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlSwapChoiceTests: XCTestCase {
    func testACompletedHeatOffersOnlyTheLanesThatHeldACar() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            for heat in f.heats { try f.engine.skipHeat(heat.id) }
            let a = f.entryID(number: 1)
            let b = f.entryID(number: 2)
            let id = try f.engine.addOneOffHeat(lanes: [nil, a, nil, b], counts: false)
            await m.stageNext()
            m.type(["", "3.1", "", "3.2"])
            m.accept()
            let heat = try XCTUnwrap(f.heat(id))
            XCTAssertEqual(m.swapChoices(for: heat), [2, 4])
            m.beginSwap(heat: id)
            m.toggleSwapLane(2)
            m.toggleSwapLane(4)
            m.confirmSwap()
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 2 }?.entry, b)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 4 }?.entry, a)
        }
    }

    func testABeforeTheRunHeatOffersEveryLaneOfTheTrack() async throws {
        for count in 2...4 {
            try await withSettingsFixture { f in
                let m = try f.raceModel(cars: 4, laneCount: count)
                await m.stageNext()
                XCTAssertEqual(m.swapChoices(for: try XCTUnwrap(m.current)), Array(1...count))
            }
        }
    }
}

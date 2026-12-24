import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class CurrentHeatLaneIdentityTests: XCTestCase {
    private struct Host: View {
        let model: RaceControlModel
        @FocusState private var focus: FocusField?

        var body: some View { CurrentHeatCard(model: model, focus: $focus) }
    }

    private struct NextHost: View {
        let model: RaceControlModel

        var body: some View { StageNextCard(model: model) }
    }

    private let cardWidth: CGFloat = 548

    private func stagedModel(_ f: SettingsFixture, carName: String) async throws -> RaceControlModel {
        try f.readyCars(3)
        try f.readyUnnumberedCar(carName: carName)
        try f.engine.buildSchedule(seed: 1)
        let m = RaceControlModel(engine: f.engine)
        await m.stageNext()
        return m
    }

    func testTheCurrentHeatNamesTheUnnumberedCarByItsCarName() async throws {
        try await withSettingsFixture { f in
            let m = try await self.stagedModel(f, carName: "Blue Streak")
            let titles = m.lanes.compactMap { lane -> String? in
                if case .car(let car) = lane.occupant { car.title } else { nil }
            }
            XCTAssertTrue(titles.contains("No number · Blue Streak"), "\(titles)")
        }
    }

    func testALongCarNameCostsTheCurrentHeatAtMostOneExtraLine() async throws {
        try await withSettingsFixture { f in
            let short = try await self.stagedModel(f, carName: "Zip")
            let before = LayoutProbe.fittingHeight(of: Host(model: short), width: self.cardWidth)
            try await withSettingsFixture { g in
                let long = try await self.stagedModel(
                    g, carName: String(repeating: "Extremely Long Car Name ", count: 6))
                let after = LayoutProbe.fittingHeight(of: Host(model: long), width: self.cardWidth)
                XCTAssertLessThanOrEqual(after - before, 24)
            }
        }
    }

    func testTheUpNextCardStaysTheSameHeightForAnyCarName() async throws {
        try await withSettingsFixture { f in
            let short = try await self.stagedModel(f, carName: "Zip")
            let before = LayoutProbe.fittingHeight(of: NextHost(model: short), width: self.cardWidth)
            try await withSettingsFixture { g in
                let long = try await self.stagedModel(
                    g, carName: String(repeating: "Extremely Long Car Name ", count: 6))
                let after = LayoutProbe.fittingHeight(of: NextHost(model: long), width: self.cardWidth)
                XCTAssertEqual(after, before, accuracy: 0.5)
            }
        }
    }
}

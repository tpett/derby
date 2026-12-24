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

    private let longName = String(repeating: "Extremely Long Car Name ", count: 6)
        .trimmingCharacters(in: .whitespaces)
    private let size = CGSize(width: 548, height: 900)

    private func inside(_ frame: CGRect, _ bounds: CGRect) -> Bool {
        frame.minX >= bounds.minX - 0.5 && frame.maxX <= bounds.maxX + 0.5
    }

    func testCurrentHeatExposesNumberCarNameAndRacerForEveryKindOfCar() async throws {
        try await withSettingsFixture { f in
            let m = try await self.stagedModel(f, carName: self.longName)
            let probe = await AccessibilityProbe(Host(model: m), size: self.size)
            defer { probe.close() }
            let labels = probe.elements().filter { $0.role == "AXUnknown" }.map(\.label)
            XCTAssertEqual(labels.count, 4, "\(labels)")
            XCTAssertTrue(labels.contains("#1, Car 1, racer Racer 1"), "\(labels)")
            XCTAssertTrue(
                labels.contains("No number, \(self.longName), racer Loose"), "\(labels)")
        }
    }

    func testCurrentHeatKeepsTimeAndOutcomeControlsAtFullTargetsBesideALongName() async throws {
        try await withSettingsFixture { f in
            let m = try await self.stagedModel(f, carName: self.longName)
            let probe = await AccessibilityProbe(Host(model: m), size: self.size)
            defer { probe.close() }
            let elements = probe.elements()
            for lane in 1...4 {
                let outcome = try XCTUnwrap(elements.first { $0.label == "Lane \(lane) outcome" })
                XCTAssertGreaterThanOrEqual(outcome.frame.height, 44)
                XCTAssertTrue(self.inside(outcome.frame, probe.bounds), "\(outcome)")
                XCTAssertTrue(elements.contains { $0.label == "Lane \(lane) time in seconds" })
            }
            let fields = await SnapshotRenderer.nativeControls(
                in: Host(model: m), size: self.size
            ).filter { $0.kind.contains("TextField") }
            XCTAssertEqual(fields.count, 4)
            XCTAssertTrue(fields.allSatisfy { $0.frame.height >= 44 }, "\(fields)")
        }
    }

    func testUpNextExposesRacerCarNameAndNumberForEveryKindOfCar() async throws {
        try await withSettingsFixture { f in
            let m = try await self.stagedModel(f, carName: self.longName)
            let probe = await AccessibilityProbe(NextHost(model: m), size: self.size)
            defer { probe.close() }
            let labels = probe.elements().filter { $0.role == "AXStaticText" }.map(\.value)
            XCTAssertTrue(labels.contains("1, Racer 1, Car 1, #1"), "\(labels)")
            XCTAssertTrue(
                labels.contains("2, Loose, \(self.longName), No number"), "\(labels)")
            XCTAssertTrue(labels.contains("4, Racer 3, Car 3, #3"), "\(labels)")
        }
    }
}

import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class CompletedHeatsLayoutTests: XCTestCase {
    private struct Host: View {
        let model: RaceControlModel
        @FocusState private var focus: FocusField?

        var body: some View { CompletedHeatsCard(model: model, focus: $focus) }
    }

    private let cardWidth: CGFloat = 640

    func testEachCompletedHeatTakesOneLineOfControls() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel(cars: 8)
            let empty = LayoutProbe.fittingHeight(of: Host(model: m), width: cardWidth)
            for _ in 0..<3 { await m.stageAndAccept() }
            let full = LayoutProbe.fittingHeight(of: Host(model: m), width: cardWidth)
            XCTAssertLessThanOrEqual((full - empty) / 3, TargetControl.minHeight + 24)
        }
    }

    func testExpandingAHeatShowsEveryLane() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel(cars: 8)
            await m.stageAndAccept()
            let collapsed = LayoutProbe.fittingHeight(of: Host(model: m), width: cardWidth)
            m.toggleExpanded(heat: f.heats[0].id)
            let expanded = LayoutProbe.fittingHeight(of: Host(model: m), width: cardWidth)
            XCTAssertGreaterThanOrEqual(expanded - collapsed, 4 * TargetControl.minHeight)
        }
    }
}

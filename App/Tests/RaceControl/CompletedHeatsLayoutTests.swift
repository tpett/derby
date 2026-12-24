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
    /// A 1440 pt window less the 240 pt sidebar, 40 pt page margins and the 24 pt column gap, halved.
    private let windowCardWidth: CGFloat = 548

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

    private func champions(_ m: RaceControlModel) -> [CompletedHeatRow] {
        m.completed.filter { $0.title.hasPrefix(ChampionLabels.prefix) }
    }

    private func builtChampionModel(_ f: SettingsFixture) throws -> RaceControlModel {
        try f.raceMainCar(1, level: 1, timeUs: 3_000_000)
        try f.raceMainCar(2, level: 2, timeUs: 3_100_000)
        ChampionModel(engine: f.engine).requestBuild()
        return RaceControlModel(engine: f.engine)
    }

    func testChampionHeatsKeepTheirNumbersWhenTheCardIsNarrow() async throws {
        try await withSettingsFixture { f in
            let m = try self.builtChampionModel(f)
            try f.raceChampionHeats()
            XCTAssertEqual(self.champions(m).count, 4)
            let roomy = LayoutProbe.fittingHeight(of: Host(model: m), width: 3000)
            let narrow = LayoutProbe.fittingHeight(of: Host(model: m), width: self.windowCardWidth)
            XCTAssertGreaterThan(narrow, roomy, "the heading was squeezed instead of given room")
        }
    }

    func testTheHeadingTooltipNamesTheHeatWhetherOrNotItIsOpen() async throws {
        try await withSettingsFixture { f in
            let m = try self.builtChampionModel(f)
            try f.raceChampionHeats()
            let row = try XCTUnwrap(self.champions(m).first)
            XCTAssertTrue(row.tooltip(expanded: false).contains(row.title))
            XCTAssertTrue(row.tooltip(expanded: false).contains(row.summary))
            XCTAssertTrue(row.tooltip(expanded: true).contains(row.title))
        }
    }
}

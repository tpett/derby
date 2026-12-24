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

    private func naturalWidth(_ title: String) -> CGFloat {
        NSHostingView(
            rootView: Text(title).font(Theme.font(size: 18, weight: .bold)).fixedSize()
        ).fittingSize.width
    }

    private func check(
        _ probe: AccessibilityProbe, titles: [String], state: String, width: CGFloat,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let elements = probe.elements()
        let at = "\(state) at \(Int(width))"
        for title in titles {
            let heading = elements.first { $0.role == "AXButton" && $0.label == title }
            XCTAssertNotNil(heading, "\(title) missing \(at)", file: file, line: line)
            if let heading {
                XCTAssertGreaterThanOrEqual(
                    heading.frame.width, naturalWidth(title), "\(title) clipped \(at)",
                    file: file, line: line)
            }
        }
        for element in elements where element.role == "AXButton" || element.role == "AXTextField" {
            XCTAssertGreaterThanOrEqual(
                element.frame.minX, probe.bounds.minX - 0.5, "\(element) left of card \(at)",
                file: file, line: line)
            XCTAssertLessThanOrEqual(
                element.frame.maxX, probe.bounds.maxX + 0.5, "\(element) right of card \(at)",
                file: file, line: line)
        }
        for element in elements
        where element.role == "AXButton"
            && ["Edit times", "Re-run", "Void"].contains(element.label)
        {
            XCTAssertGreaterThanOrEqual(
                element.frame.height, 44, "\(element) short \(at)", file: file, line: line)
        }
    }

    func testEveryChampionHeatKeepsItsFullNameAndItsActionsInsideTheCardWhileResizing() async throws {
        for state in ["collapsed", "expanded", "editing"] {
            try await withSettingsFixture { f in
                let m = try self.builtChampionModel(f)
                try f.raceChampionHeats()
                let titles = self.champions(m).map(\.title)
                XCTAssertEqual(Set(titles).count, 4)
                XCTAssertTrue(titles.allSatisfy { $0.range(of: #"Heat \d of 4$"#, options: .regularExpression) != nil })
                let first = try XCTUnwrap(self.champions(m).first).id
                if state == "expanded" { m.toggleExpanded(heat: first) }
                if state == "editing" { m.beginEdit(heat: first) }
                let probe = await AccessibilityProbe(
                    Host(model: m), size: CGSize(width: 548, height: 2400))
                defer { probe.close() }
                for width: CGFloat in [548, 800, 1100, 3000, 1100, 800, 548] {
                    await probe.resize(to: CGSize(width: width, height: 2400))
                    self.check(probe, titles: titles, state: state, width: width)
                }
            }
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

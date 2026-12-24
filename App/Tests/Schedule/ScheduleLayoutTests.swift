import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class ScheduleLayoutTests: XCTestCase {
    private let tableWidthAt1440: CGFloat = 708

    func testTheHeatTableFitsBesideTheSetupColumnInA1440Window() async throws {
        try await withSettingsFixture { f in
            _ = try f.raceModel()
            let card = ScheduleTableCard(model: ScheduleModel(engine: f.engine))
            let width = try await LayoutProbe.narrowestWidth(of: card)
            XCTAssertLessThanOrEqual(width, tableWidthAt1440)
        }
    }

    func testAVoidedHeatOffersRestoreAndStillFitsTheTable() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let model = ScheduleModel(engine: f.engine)
            model.build()
            model.skip(try XCTUnwrap(f.engine.snapshot.schedule.heats.first).id)
            let card = ScheduleTableCard(model: model)
            let text = try await SnapshotRenderer.visibleText(
                of: card, size: CGSize(width: tableWidthAt1440, height: 900))
            XCTAssertTrue(text.contains { $0.contains("Restore") }, "\(text)")
            let width = try await LayoutProbe.narrowestWidth(of: card)
            XCTAssertLessThanOrEqual(width, tableWidthAt1440)
        }
    }

    func testTheBuildReviewNamesEachCarLeftOutWithItsReason() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            try f.engine.addEntry(
                EntryDetails(
                    racerName: "Latecomer", carName: "Comet", levelID: LevelID(1),
                    class: .official, bodyType: .wood), carNumber: 50)
            let model = ScheduleModel(engine: f.engine)
            model.build()
            let sheet = BuildReviewSheet(
                review: try XCTUnwrap(model.buildReview), confirmLabel: "Build schedule",
                confirm: {}, cancel: {})
            let text = try await SnapshotRenderer.visibleText(
                of: sheet, size: CGSize(width: 520, height: 420)
            ).joined(separator: " ")
            XCTAssertTrue(text.contains("Latecomer"), text)
            XCTAssertTrue(text.contains("Not here"), text)
            XCTAssertTrue(text.contains("Continue"), text)
            XCTAssertTrue(text.contains("Cancel"), text)
        }
    }
}

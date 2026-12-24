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

    func testAVoidedHeatRowStillFitsTheTable() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let model = ScheduleModel(engine: f.engine)
            model.build()
            model.skip(try XCTUnwrap(f.engine.snapshot.schedule.heats.first).id)
            let card = ScheduleTableCard(model: model)
            let width = try await LayoutProbe.narrowestWidth(of: card)
            XCTAssertLessThanOrEqual(width, tableWidthAt1440)
        }
    }
}

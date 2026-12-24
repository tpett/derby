import DerbyCore
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class ScoringConfirmationTargetsTests: XCTestCase {
    func testBothConfirmationButtonsAreAtLeast44PointsTall() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let model = SettingsModel(engine: f.engine, assessBackup: { _ in [] }, timerTimeout: InMemoryTimerTimeout())
            model.edit(.dropSlowest) { $0.dropSlowest = false }
            XCTAssertNotNil(model.pending)
            let buttons = await InteractiveRegions.measure(
                ScoringConfirmation(model: model), size: CGSize(width: 460, height: 400), roles: [.button])
            XCTAssertEqual(
                Set(buttons.map(\.label)), ["Keep current scoring", "Change scoring"], "\(buttons)")
            for button in buttons {
                XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(button)")
            }
        }
    }
}

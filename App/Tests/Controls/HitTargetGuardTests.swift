import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class HitTargetGuardTests: XCTestCase {
    private let minimum: CGFloat = 44

    private func managementShots(_ scenario: VisualQAScenario) -> [Shot] {
        scenario.shots().filter { $0.name.hasPrefix("admin-") || $0.name.hasPrefix("sheet-") }
            .filter { $0.name != "admin-sidebar" && !$0.name.hasSuffix("-tall") }
    }

    func testNoNativeControlOnAManagementScreenIsShorterThanTheHitTarget() async throws {
        let scenario = try await VisualQAScenario.make()
        var short: [String] = []
        var measured = 0
        for shot in managementShots(scenario) {
            let controls = await SnapshotRenderer.nativeControls(in: shot.view, size: shot.size)
            measured += controls.count
            short += controls.filter { $0.frame.height < minimum }.map { "\(shot.name): \($0)" }
        }
        await scenario.close()
        XCTAssertGreaterThan(measured, 0, "the walk found no controls at all")
        XCTAssertEqual(short, [])
    }
}

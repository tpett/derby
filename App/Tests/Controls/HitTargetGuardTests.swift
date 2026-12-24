import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class HitTargetGuardTests: XCTestCase {
    private typealias Measured = (measured: Int, short: [String], kinds: Set<String>)

    private func shortControls(_ shotNames: [String]) async throws -> Measured {
        let scenario = try await VisualQAScenario.make()
        var measured = 0
        var short: [String] = []
        var kinds = Set<String>()
        for shot in scenario.shots() where shotNames.contains(shot.name) {
            let controls = await SnapshotRenderer.nativeControls(in: shot.view, size: shot.size)
            measured += controls.count
            kinds.formUnion(controls.map(\.kind))
            short += controls.filter { $0.frame.height < TargetControl.minHeight }.map { "\(shot.name): \($0)" }
        }
        await scenario.close()
        return (measured, short, kinds)
    }

    func testRaceControlHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-race-control", "admin-race-control-finished"])
        XCTAssertEqual(result.short, [])
        XCTAssertTrue(result.kinds.contains("AXButton"), "SwiftUI-drawn buttons should be measured: \(result.kinds)")
        XCTAssertGreaterThan(result.measured, 0, "the heat's time fields should be measured")
    }

    func testRosterHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-roster"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0, "the search and form fields should be measured")
    }

    func testScheduleHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-schedule", "admin-schedule-finished"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0)
    }

    func testJudgingHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-judging"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0)
    }

    func testTimerHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-timer"])
        XCTAssertEqual(result.short, [])
    }

    func testTimerLabHasNoShortNativeControl() async throws {
        let result = try await shortControls(["sheet-timer-lab", "sheet-timer-lab-custom"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0, "the profile fields should be measured")
    }

    func testSettingsHasNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-event-settings"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0)
    }

    func testWelcomeAndEventSheetsHaveNoShortNativeControl() async throws {
        let result = try await shortControls(["admin-welcome", "sheet-create-event", "sheet-restore-backup"])
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0)
    }
}

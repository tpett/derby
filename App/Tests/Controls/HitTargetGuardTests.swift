import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class HitTargetGuardTests: XCTestCase {
    /// The spec floor from docs/screens.md, written out so a change to the shared control height cannot loosen it.
    private static let specFloor: CGFloat = 44

    static func tooShort(_ controls: [NativeControl], in shot: String) -> [String] {
        controls.filter { $0.frame.height < specFloor }.map { "\(shot): \($0)" }
    }

    private typealias Measured = (measured: Int, short: [String], kinds: Set<String>)

    private func shortControls(_ shotNames: [String], needs: VisualQANeeds = .midRace) async throws -> Measured {
        try await VisualQAScenario.with(needs: needs) { scenario in
            var measured = 0
            var short: [String] = []
            var kinds = Set<String>()
            for shot in try scenario.shots(named: shotNames) {
                let controls = await SnapshotRenderer.nativeControls(in: shot.view, size: shot.size)
                measured += controls.count
                kinds.formUnion(controls.map(\.kind))
                short += Self.tooShort(controls, in: shot.name)
            }
            return (measured, short, kinds)
        }
    }

    func testAnUndersizedControlFailsTheSameCheck() async {
        let size = CGSize(width: 300, height: 200)
        let fixture = VStack {
            Button("Short") {}.buttonStyle(.plain)
            DisclosureGroup("Details") { Text("More") }
            TextEditor(text: .constant("bytes")).frame(height: 30)
        }
        let framed = fixture.frame(width: size.width, height: size.height)
        let controls = await SnapshotRenderer.nativeControls(in: framed, size: size)
        XCTAssertEqual(Set(Self.tooShort(controls, in: "fixture").map { $0.split(separator: " ")[1] }).count, 3)
    }

    func testAuditLogHasNoShortNativeControl() async throws {
        let result = try await shortControls(["sheet-audit-log"], needs: [])
        XCTAssertEqual(result.short, [])
        XCTAssertTrue(result.kinds.contains("AXButton"), "\(result.kinds)")
    }

    func testRaceControlHasNoShortNativeControl() async throws {
        let result = try await shortControls(
            ["admin-race-control", "admin-race-control-finished"], needs: [.midRace, .finished])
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
        let result = try await shortControls(
            ["admin-schedule", "admin-schedule-finished"], needs: [.midRace, .finished])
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
        let result = try await shortControls(
            ["admin-welcome", "sheet-create-event", "sheet-restore-backup"], needs: .welcome)
        XCTAssertEqual(result.short, [])
        XCTAssertGreaterThan(result.measured, 0)
    }
}

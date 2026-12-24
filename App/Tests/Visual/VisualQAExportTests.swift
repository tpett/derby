import AppKit
import XCTest

@testable import DerbyApp

/// The manual visual-QA action: renders every screen to PNGs in a folder of its own. Run it with `script/visual-qa`.
@MainActor
final class VisualQAExportTests: XCTestCase {
    func testExportEveryScreenAsPNG() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["DERBY_VISUAL_QA_EXPORT"] == "1",
            "manual visual-QA export; run script/visual-qa")
        let run = VisualQARun()
        let dark = ProcessInfo.processInfo.environment["DERBY_VISUAL_QA_SYSTEM_APPEARANCE"] == "dark"
        try await SystemAppearance.with(dark ? .darkAqua : .aqua, launched: true) {
            try await VisualQAScenario.with { scenario in try await export(scenario, to: run) }
        }
    }

    private func export(_ scenario: VisualQAScenario, to run: VisualQARun) async throws {
        let shots = scenario.shots()
        XCTAssertGreaterThan(shots.count, 20)
        for shot in shots {
            let image = try await SnapshotRenderer.render(shot.view, size: shot.size)
            XCTAssertEqual(image.pixelsWide, Int(shot.size.width), shot.name)
            XCTAssertEqual(image.pixelsHigh, Int(shot.size.height), shot.name)
            XCTAssertGreaterThan(image.distinctSampledColors, 1, "\(shot.name) rendered blank")
            _ = try run.write(image, named: shot.name)
        }
        print("VISUAL-QA screenshots: \(run.directory.path)")
    }
}

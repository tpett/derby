import AppKit
import XCTest

@testable import DerbyApp

/// A cheap render of a few representative screens on every run; `VisualQAExportTests` renders all of them.
@MainActor
final class VisualQASmokeTests: XCTestCase {
    private static let names = ["admin-race-control", "admin-roster", "public-now-racing", "public-standings"]

    func testRepresentativeScreensRenderAtTheirSizeAndAreNotBlank() async throws {
        try await VisualQAScenario.with(needs: .midRace) { scenario in
            for shot in try scenario.shots(named: Self.names) {
                let image = try await SnapshotRenderer.render(shot.view, size: shot.size)
                XCTAssertEqual(image.pixelsWide, Int(shot.size.width), shot.name)
                XCTAssertEqual(image.pixelsHigh, Int(shot.size.height), shot.name)
                XCTAssertGreaterThan(image.distinctSampledColors, 1, "\(shot.name) rendered blank")
            }
        }
    }

    func testRenderingTheSameSceneTwiceGivesTheSamePixels() async throws {
        try await VisualQAScenario.with(needs: .midRace) { scenario in
            let shot = try XCTUnwrap(try scenario.shots(named: ["public-standings"]).first)
            let first = try await SnapshotRenderer.render(shot.view, size: shot.size)
            let second = try await SnapshotRenderer.render(shot.view, size: shot.size)
            XCTAssertTrue(first.hasSamePixels(as: second))
        }
    }
}

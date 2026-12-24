import AppKit
import XCTest

@testable import DerbyApp

@MainActor
final class VisualQASnapshotTests: XCTestCase {
    func testEveryScreenRendersANonEmptyImageOfItsSize() async throws {
        let scenario = try await VisualQAScenario.make()
        defer { scenario.close() }
        let directory = VisualQAOutput.directory
        try? FileManager.default.removeItem(at: directory)

        let shots = scenario.shots()
        XCTAssertGreaterThan(shots.count, 20)
        for shot in shots {
            let image = try SnapshotRenderer.render(shot.view, size: shot.size)
            XCTAssertEqual(image.pixelsWide, Int(shot.size.width), shot.name)
            XCTAssertEqual(image.pixelsHigh, Int(shot.size.height), shot.name)
            XCTAssertGreaterThan(image.distinctSampledColors, 3, "\(shot.name) rendered blank")
            let url = try VisualQAOutput.write(image, named: shot.name)
            XCTAssertGreaterThan(try Data(contentsOf: url).count, 1_000, shot.name)
        }
        print("VISUAL-QA screenshots: \(directory.path)")
    }

    func testRenderingTheSameViewTwiceGivesTheSamePixels() throws {
        let view = ThemeSwatchView()
        let first = try SnapshotRenderer.render(view, size: CGSize(width: 200, height: 100))
        let second = try SnapshotRenderer.render(view, size: CGSize(width: 200, height: 100))
        XCTAssertEqual(first.tiffRepresentation, second.tiffRepresentation)
    }
}

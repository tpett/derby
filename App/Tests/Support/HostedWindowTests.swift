import AppKit
import Observation
import SwiftUI
import XCTest

@testable import DerbyApp

@Observable @MainActor
private final class TaskProbe {
    var started = false
    var stopped = false
}

private struct TaskOwningView: View {
    let probe: TaskProbe

    var body: some View {
        Color.red.task {
            probe.started = true
            do {
                try await Task.sleep(for: .seconds(3600))
            } catch {
                probe.stopped = true
            }
        }
    }
}

@MainActor
final class HostedWindowTests: XCTestCase {
    func testATaskOwnedByTheHostedViewStopsWhenTheMeasurementEnds() async throws {
        let probe = TaskProbe()
        var closed: HostedWindow?
        await HostedWindow.with(TaskOwningView(probe: probe), size: CGSize(width: 40, height: 40)) { hosted in
            try? await BoundedWait.require("the hosted view's task to start") { probe.started }
            XCTAssertFalse(probe.stopped)
            closed = hosted
        }
        XCTAssertEqual(closed?.isClosed, true)
        XCTAssertNil(closed?.window.contentView)
        XCTAssertEqual(closed?.window.isVisible, false)
        await waitUntil("the hosted view's task to be cancelled") { probe.stopped }
    }

    func testTheWindowIsTornDownWhenTheMeasurementThrows() async {
        struct Boom: Error {}
        var closed: HostedWindow?
        do {
            try await HostedWindow.with(Color.red, size: CGSize(width: 40, height: 40)) { hosted in
                closed = hosted
                throw Boom()
            }
            XCTFail("expected the body's error")
        } catch {
            XCTAssertTrue(error is Boom)
        }
        XCTAssertEqual(closed?.isClosed, true)
    }
}

@MainActor
final class VisualQARunTests: XCTestCase {
    private func image() throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return rep
    }

    func testTwoRunsKeepSeparateFoldersAndRemovingOneLeavesTheOther() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(
            "derby-run-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let first = VisualQARun(base: base)
        let second = VisualQARun(base: base)
        XCTAssertNotEqual(first.directory, second.directory)
        let firstFile = try first.write(try image(), named: "admin-race-control")
        let secondFile = try second.write(try image(), named: "admin-race-control")
        first.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondFile.path))
    }
}

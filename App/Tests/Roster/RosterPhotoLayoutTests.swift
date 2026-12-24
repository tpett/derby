import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class RosterPhotoLayoutTests: XCTestCase {
    private struct Shape {
        let name: String
        let pixels: (Int, Int)
        let points: (Int, Int)
    }

    private let shapes = [
        Shape(name: "landscape", pixels: (160, 120), points: (4000, 3000)),
        Shape(name: "portrait", pixels: (120, 160), points: (3000, 4000)),
        Shape(name: "panorama", pixels: (240, 60), points: (12000, 3000)),
        Shape(name: "huge", pixels: (160, 120), points: (12000, 9000)),
        Shape(name: "tiny", pixels: (40, 30), points: (40, 30)),
    ]

    private func photoFile(_ f: SettingsFixture, _ shape: Shape) throws -> URL {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: shape.pixels.0, pixelsHigh: shape.pixels.1, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.red.setFill()
        CGRect(x: 0, y: 0, width: shape.pixels.0, height: shape.pixels.1).fill()
        NSGraphicsContext.restoreGraphicsState()
        rep.size = CGSize(width: shape.points.0, height: shape.points.1)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = try f.writeFile("\(shape.name).png", data)
        let image = try XCTUnwrap(NSImage(contentsOf: url))
        XCTAssertEqual(Int(image.size.width), shape.points.0, "\(shape.name) keeps its natural size")
        return url
    }

    private func frame(_ label: String, in host: NSView) -> CGRect? {
        AccessibilityTree.elements(in: host).first { $0.primaryText == label }?.frame
    }

    private func showsPhoto(in hosted: HostedWindow) -> Bool {
        let host = hosted.host
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        for y in stride(from: 0, to: rep.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.7, color.greenComponent < 0.35, color.blueComponent < 0.35 { return true }
            }
        }
        return false
    }

    private func checkLayout(width: CGFloat, saved: Bool) async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(
                EntryDetails(
                    racerName: "Ann", carName: "Rocket", levelID: LevelID(1), class: .official,
                    bodyType: .wood),
                carNumber: 1)
            let model = RosterModel(engine: f.engine)
            if saved { model.edit(id) }
            let size = CGSize(width: width, height: 900)
            try await HostedWindow.with(RosterFormView(model: model), size: size, styleMask: [.titled], isKey: true) {
                hosted in
                await hosted.settle()
                await waitPolling("the placeholder frame") { self.frame("Car photo", in: hosted.host) != nil }
                let placeholder = self.frame("Car photo", in: hosted.host)
                for shape in self.shapes {
                    let url = try self.photoFile(f, shape)
                    if saved {
                        await model.attachPhoto(from: url)
                    } else {
                        await model.attachPhoto(from: url)
                        XCTAssertEqual(model.photoURL, url)
                    }
                    await hosted.settle()
                    await waitPolling("\(shape.name) to load into the preview") {
                        hosted.pass()
                        return self.showsPhoto(in: hosted)
                    }
                    await hosted.settle()
                    let context = "\(shape.name) at \(Int(width)) pt, saved \(saved)"
                    let photo = try XCTUnwrap(self.frame("Car photo", in: hosted.host), context)
                    let weight = try XCTUnwrap(self.frame("Weight in ounces", in: hosted.host), context)
                    let take = try XCTUnwrap(self.frame("Take photo…", in: hosted.host), context)
                    let window = hosted.window.frame
                    XCTAssertEqual(photo.size, placeholder?.size, "preview keeps the placeholder frame: \(context)")
                    XCTAssertEqual(photo.width / photo.height, 4.0 / 3.0, accuracy: 0.02, context)
                    XCTAssertGreaterThanOrEqual(photo.minX, window.minX, context)
                    XCTAssertLessThanOrEqual(photo.width, 222.5, context)
                    XCTAssertFalse(photo.intersects(weight), "photo overlaps the weight field: \(context)")
                    XCTAssertGreaterThanOrEqual(take.minX, photo.minX - 1, context)
                    XCTAssertLessThanOrEqual(take.maxX, photo.maxX + 1, context)
                    XCTAssertEqual(photo.minX, placeholder?.minX ?? 0, accuracy: 1, context)
                }
            }
        }
    }

    func testAPendingPhotoOfAnyShapeStaysInsideItsColumnAtTheNarrowestWindow() async throws {
        try await checkLayout(width: 720, saved: false)
    }

    func testAPendingPhotoOfAnyShapeStaysInsideItsColumnAtAWideWindow() async throws {
        try await checkLayout(width: 1400, saved: false)
    }

    func testASavedPhotoOfAnyShapeStaysInsideItsColumn() async throws {
        try await checkLayout(width: 720, saved: true)
    }
}

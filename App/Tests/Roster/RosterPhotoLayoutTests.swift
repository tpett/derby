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
        NSColor.magenta.setFill()
        CGRect(x: 0, y: 0, width: shape.pixels.0, height: shape.pixels.1).fill()
        NSGraphicsContext.restoreGraphicsState()
        rep.size = CGSize(width: shape.points.0, height: shape.points.1)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = try f.writeFile("\(shape.name).png", data)
        let image = try XCTUnwrap(NSImage(contentsOf: url))
        XCTAssertEqual(Int(image.size.width), shape.points.0, "\(shape.name) keeps its natural size")
        let back = try XCTUnwrap(NSBitmapImageRep(data: data))
        let center = try XCTUnwrap(back.colorAt(x: back.pixelsWide / 2, y: back.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(center.blueComponent, 0.8, "\(shape.name) is drawn magenta: \(center)")
        XCTAssertGreaterThan(center.alphaComponent, 0.9, "\(shape.name) is opaque")
        return url
    }

    private func frame(_ label: String, in host: NSView) -> CGRect? {
        AccessibilityTree.elements(in: host).first { $0.primaryText == label }?.frame
    }

    /// The bounds, in the host view's coordinates, of everything drawn in the test photos' magenta.
    private func redBounds(in hosted: HostedWindow) -> CGRect? {
        let host = hosted.host
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / host.bounds.width
        var found: CGRect?
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                guard color.redComponent > 0.8, color.greenComponent < 0.2, color.blueComponent > 0.8 else {
                    continue
                }
                let point = CGRect(x: CGFloat(x) / scale, y: CGFloat(y) / scale, width: 0, height: 0)
                found = found.map { $0.union(point) } ?? point
            }
        }
        return found
    }

    private func hostRect(_ screen: CGRect, in hosted: HostedWindow) -> CGRect {
        let inWindow = hosted.window.convertFromScreen(screen)
        var rect = hosted.host.convert(inWindow, from: nil)
        if !hosted.host.isFlipped { rect.origin.y = hosted.host.bounds.height - rect.maxY }
        return rect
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
            let form = RosterFormView(model: model)
            try await HostedWindow.with(form, size: size, styleMask: [.titled], lightAppearance: true, isKey: true) {
                hosted in
                await waitPolling("the photo panel") { self.frame("Car photo", in: hosted.host) != nil }
                await hosted.settle()
                let screenFrame = try XCTUnwrap(self.frame("Car photo", in: hosted.host))
                let panel = self.hostRect(screenFrame, in: hosted).insetBy(dx: 1, dy: 1)
                let weight = self.hostRect(try XCTUnwrap(self.frame("Weight in ounces", in: hosted.host)), in: hosted)
                let take = self.hostRect(try XCTUnwrap(self.frame("Take photo…", in: hosted.host)), in: hosted)
                XCTAssertEqual(panel.width / panel.height, 4.0 / 3.0, accuracy: 0.03)
                XCTAssertLessThanOrEqual(panel.width, 222, "the photo column is 220 pt wide")
                for shape in self.shapes {
                    let url = try self.photoFile(f, shape)
                    await model.attachPhoto(from: url)
                    let context = "\(shape.name) at \(Int(width)) pt, saved \(saved)"
                    await waitPolling("\(shape.name) to load into the preview", timeout: .seconds(40)) {
                        hosted.pass()
                        return self.redBounds(in: hosted) != nil
                    }
                    await hosted.settle()
                    let red = try XCTUnwrap(self.redBounds(in: hosted), context).insetBy(dx: -2, dy: -2)
                    XCTAssertTrue(
                        panel.insetBy(dx: -4, dy: -4).contains(red),
                        "photo spills out of its frame \(red) vs \(panel): \(context)")
                    XCTAssertGreaterThan(red.width, panel.width * 0.85, "photo fills the frame width: \(context)")
                    XCTAssertGreaterThan(red.height, panel.height * 0.85, "photo fills the frame height: \(context)")
                    XCTAssertFalse(red.intersects(weight), "photo overlaps the weight field: \(context)")
                    XCTAssertGreaterThanOrEqual(take.minX, panel.minX - 2, context)
                    XCTAssertLessThanOrEqual(take.maxX, panel.maxX + 2, context)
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

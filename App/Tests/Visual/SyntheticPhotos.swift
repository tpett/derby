import AppKit
import DerbyCore

@testable import DerbyApp

/// 4:3 gradients, one hue per car, so photo tiles are visible without any real image.
final class SyntheticPhotos: PhotoProvider {
    private var cache: [EntryID: Data] = [:]
    private let entries: Set<EntryID>

    init(entries: [EntryID]) { self.entries = Set(entries) }

    func hasPhoto(for entry: EntryID) -> Bool { entries.contains(entry) }

    func photoImage(for entry: EntryID) -> NSImage? {
        photoData(for: entry).flatMap { NSImage(data: $0) }
    }

    private func photoData(for entry: EntryID) -> Data? {
        guard entries.contains(entry) else { return nil }
        if let cached = cache[entry] { return cached }
        let data = render(hue: CGFloat(entry.rawValue % 12) / 12)
        cache[entry] = data
        return data
    }

    private func render(hue: CGFloat) -> Data? {
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 480, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let top = NSColor(hue: hue, saturation: 0.45, brightness: 0.85, alpha: 1)
        let bottom = NSColor(hue: hue, saturation: 0.6, brightness: 0.45, alpha: 1)
        NSGradient(starting: top, ending: bottom)?.draw(in: NSRect(x: 0, y: 0, width: 640, height: 480), angle: 270)
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: NSRect(x: 140, y: 150, width: 360, height: 120), xRadius: 30, yRadius: 30).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}

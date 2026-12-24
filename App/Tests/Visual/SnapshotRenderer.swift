import AppKit
import SwiftUI

@testable import DerbyApp

enum SnapshotError: Error {
    case noBitmap
    case noPNG
    case missingHeat(Int)
}

@MainActor
enum SnapshotRenderer {
    private static let stableRenderLimit = 5

    /// The image once two displays in a row, separated by a settled layout, are the same pixels.
    static func render<V: View>(_ view: V, size: CGSize) async throws -> NSBitmapImageRep {
        try await HostedWindow.with(
            view.appDefaultFont().frame(width: size.width, height: size.height), size: size
        ) { hosted in
            var image = try bitmap(of: hosted.host, size: size)
            for _ in 0..<stableRenderLimit {
                await hosted.settle()
                let next = try bitmap(of: hosted.host, size: size)
                if next.hasSamePixels(as: image) { return next }
                image = next
            }
            return image
        }
    }

    /// Every native AppKit control the view puts on screen, with the frame it is laid out at, once the set stops changing
    /// (views that load their content asynchronously fill in late).
    static func nativeControls<V: View>(in view: V, size: CGSize) async -> [NativeControl] {
        await HostedWindow.with(
            view.appDefaultFont().frame(width: size.width, height: size.height), size: size
        ) { hosted in
            var previous = NativeControl.collect(in: hosted.host)
            for _ in 0..<100 {
                await hosted.settle()
                let current = NativeControl.collect(in: hosted.host)
                if current.map(\.description) == previous.map(\.description) { return current }
                previous = current
            }
            return previous
        }
    }

    /// The view drawn over the window background it would sit on as a sheet or window, in the host's effective appearance.
    static func bitmap(of host: NSView, size: CGSize) throws -> NSBitmapImageRep {
        let view = try makeBitmap(size: size)
        host.cacheDisplay(in: host.bounds, to: view)
        let result = try makeBitmap(size: size)
        guard let context = NSGraphicsContext(bitmapImageRep: result) else { throw SnapshotError.noBitmap }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        var backdrop = NSColor.windowBackgroundColor
        host.effectiveAppearance.performAsCurrentDrawingAppearance {
            backdrop = NSColor.windowBackgroundColor.usingColorSpace(.deviceRGB) ?? backdrop
        }
        backdrop.setFill()
        CGRect(origin: .zero, size: size).fill()
        let overlay = NSImage(size: size)
        overlay.addRepresentation(view)
        overlay.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return result
    }

    private static func makeBitmap(size: CGSize) throws -> NSBitmapImageRep {
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw SnapshotError.noBitmap }
        rep.size = size
        return rep
    }
}

extension NSBitmapImageRep {
    func hasSamePixels(as other: NSBitmapImageRep) -> Bool {
        guard pixelsWide == other.pixelsWide, pixelsHigh == other.pixelsHigh, bytesPerRow == other.bytesPerRow,
            let mine = bitmapData, let theirs = other.bitmapData
        else { return false }
        return memcmp(mine, theirs, bytesPerRow * pixelsHigh) == 0
    }

    /// Distinct colors among a 32 x 32 grid of pixels; 1 means the image is one flat color.
    var distinctSampledColors: Int {
        var seen = Set<UInt32>()
        for row in 0..<32 {
            for column in 0..<32 {
                let x = (pixelsWide - 1) * column / 31
                let y = (pixelsHigh - 1) * row / 31
                guard let color = colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let red = UInt32(color.redComponent * 255)
                let green = UInt32(color.greenComponent * 255)
                let blue = UInt32(color.blueComponent * 255)
                seen.insert(red << 16 | green << 8 | blue)
            }
        }
        return seen.count
    }
}

/// One export's own screenshot folder, so concurrent runs and repeated runs never delete or overwrite each other's PNGs.
struct VisualQARun {
    let directory: URL

    init(base: URL = VisualQARun.defaultBase, id: String = VisualQARun.freshID()) {
        directory = base.appendingPathComponent(id, isDirectory: true)
    }

    static var defaultBase: URL {
        if let override = ProcessInfo.processInfo.environment["DERBY_VISUAL_QA_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/visual-qa", isDirectory: true)
    }

    static func freshID() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        return "\(stamp)-\(UUID().uuidString.prefix(8))"
    }

    func write(_ image: NSBitmapImageRep, named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = image.representation(using: .png, properties: [:]) else {
            throw SnapshotError.noPNG
        }
        let url = directory.appendingPathComponent("\(name).png")
        try data.write(to: url)
        return url
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

struct Shot {
    var name: String
    var size: CGSize
    var needs: VisualQANeeds
    private let build: () -> AnyView

    var view: AnyView { build() }

    /// The view is built when read, so a test that renders one shot does not pay for the others.
    init<V: View>(
        _ name: String, needs: VisualQANeeds = [], width: CGFloat, height: CGFloat,
        _ view: @autoclosure @escaping () -> V
    ) {
        self.name = name
        self.needs = needs
        size = CGSize(width: width, height: height)
        build = { AnyView(view()) }
    }
}

struct NativeControl: CustomStringConvertible {
    var kind: String
    var label: String
    var frame: CGRect
    var screenFrame: CGRect

    var description: String { "\(kind) \"\(label)\" \(Int(frame.width))x\(Int(frame.height))" }

    @MainActor
    static func collect(in root: NSView) -> [NativeControl] {
        var found: [NativeControl] = []
        var areas: [TextFieldHitArea.HitView] = []
        func areasIn(_ view: NSView) {
            if let area = view as? TextFieldHitArea.HitView { areas.append(area) }
            view.subviews.forEach(areasIn)
        }
        areasIn(root)
        func targetHeight(_ control: NSControl) -> CGFloat {
            guard let field = control as? NSTextField else { return control.frame.height }
            let covering = areas.filter { $0.contains(field) }.map(\.bounds.height)
            return max(control.frame.height, covering.max() ?? 0)
        }
        func visit(_ view: NSView) {
            guard !view.isHidden else { return }
            if let control = view as? NSControl, isInteractive(control) {
                let label = control.accessibilityLabel() ?? (control as? NSButton)?.title ?? control.stringValue
                found.append(
                    NativeControl(
                        kind: String(describing: type(of: control)), label: label,
                        frame: CGRect(
                            origin: control.frame.origin,
                            size: CGSize(width: control.frame.width, height: targetHeight(control))),
                        screenFrame: control.window?.convertToScreen(control.convert(control.bounds, to: nil))
                            ?? .zero))
            }
            view.subviews.forEach(visit)
        }
        visit(root)
        return found + hostedRegions(in: root, excluding: found)
    }

    private static let interactiveRoles: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField",
        "AXTextArea", "AXComboBox", "AXSlider", "AXIncrementor", "AXDisclosureTriangle",
    ]

    /// SwiftUI draws plain-style buttons, disclosures and editors without an NSControl; their accessibility
    /// elements carry the hit frames (zero-area ones are not on screen).
    /// The page-up and page-down areas of a system scroll bar are AXButtons whose size follows the scroll position, so scroll bars are skipped.
    /// Table rows are not children of the table's accessibility element, so each row view and its subviews are visited, creating the rows that scrolling would. Elements standing in for an NSControl already collected are skipped.
    @MainActor
    private static func hostedRegions(in root: NSView, excluding native: [NativeControl]) -> [NativeControl] {
        func read(_ element: NSObject, _ key: String) -> Any? {
            element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key) : nil
        }
        let covered = native.map(\.screenFrame)
        var found: [NativeControl] = []
        func visit(_ element: NSObject) {
            let role = read(element, "accessibilityRole") as? String
            if role == "AXScrollBar" { return }
            if let role, interactiveRoles.contains(role),
                let frame = (read(element, "accessibilityFrame") as? NSValue)?.rectValue,
                frame.width > 0, frame.height > 0,
                !covered.contains(where: { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) })
            {
                let label = read(element, "accessibilityLabel") as? String ?? ""
                found.append(NativeControl(kind: role, label: label, frame: frame, screenFrame: frame))
            }
            for child in read(element, "accessibilityChildren") as? [NSObject] ?? [] { visit(child) }
        }
        visit(root)
        for table in tables(in: root) {
            for row in 0..<table.numberOfRows {
                guard let rowView = table.rowView(atRow: row, makeIfNecessary: true) else { continue }
                func visitViews(_ view: NSView) {
                    visit(view)
                    view.subviews.forEach(visitViews)
                }
                visitViews(rowView)
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert("\($0.kind) \($0.frame)").inserted }
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
    }

    @MainActor
    private static func isInteractive(_ control: NSControl) -> Bool {
        if control is NSScroller || control is NSTableView { return false }
        if let field = control as? NSTextField { return field.isEditable }
        return true
    }
}

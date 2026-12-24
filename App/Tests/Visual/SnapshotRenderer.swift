import AppKit
import SwiftUI
import Vision

@testable import DerbyApp

enum SnapshotError: Error {
    case noBitmap
    case noPNG
    case missingHeat(Int)
}

@MainActor
enum SnapshotRenderer {
    static func render<V: View>(_ view: V, size: CGSize) async throws -> NSBitmapImageRep {
        let (host, window) = await hosted(view, size: size)
        defer { window.orderOut(nil) }

        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw SnapshotError.noBitmap }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// The text a reader would see in the rendered view, found by text recognition.
    static func visibleText<V: View>(of view: V, size: CGSize) async throws -> [String] {
        let image = try await render(view, size: size)
        guard let cgImage = image.cgImage else { throw SnapshotError.noBitmap }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// Every native AppKit control the view puts on screen, with the frame it is laid out at, once the set stops changing
    /// (views that load their content asynchronously fill in late).
    static func nativeControls<V: View>(in view: V, size: CGSize) async -> [NativeControl] {
        let (host, window) = await hosted(view, size: size)
        defer { window.orderOut(nil) }
        var previous = NativeControl.collect(in: host)
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(30))
            await settle(host)
            let current = NativeControl.collect(in: host)
            if current.map(\.description) == previous.map(\.description) { return current }
            previous = current
        }
        return previous
    }

    private static func hosted<V: View>(_ view: V, size: CGSize) async -> (NSHostingView<some View>, NSWindow) {
        // SwiftUI builds its accessibility elements only once the process reports an assistive client.
        for name in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            NSApp.accessibilitySetOverrideValue(true, forAttribute: NSAccessibility.Attribute(rawValue: name))
        }
        let host = NSHostingView(rootView: view.appDefaultFont().frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        await settle(host)
        return (host, window)
    }

    private static func settle(_ host: NSHostingView<some View>) async {
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            await Task.yield()
            turnRunLoop()
        }
    }

    private static func turnRunLoop() {
        RunLoop.current.run(mode: .default, before: Date())
    }
}

extension NSBitmapImageRep {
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

enum VisualQAOutput {
    static var directory: URL { base.appendingPathComponent("screenshots", isDirectory: true) }

    private static var base: URL {
        if let override = ProcessInfo.processInfo.environment["DERBY_VISUAL_QA_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/visual-qa", isDirectory: true)
    }

    static func write(_ image: NSBitmapImageRep, named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = image.representation(using: .png, properties: [:]) else {
            throw SnapshotError.noPNG
        }
        let url = directory.appendingPathComponent("\(name).png")
        try data.write(to: url)
        return url
    }
}

struct ThemeSwatchView: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach([ThemeToken.navyDeep, .orange, .sky, .tan, .green], id: \.self) { token in
                Theme.color(token)
            }
        }
    }
}

struct Shot {
    var name: String
    var size: CGSize
    var view: AnyView

    init(_ name: String, width: CGFloat, height: CGFloat, _ view: some View) {
        self.name = name
        size = CGSize(width: width, height: height)
        self.view = AnyView(view)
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

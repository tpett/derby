import AppKit
import SwiftUI

@testable import DerbyApp

/// The interactive regions a user can click, read from the accessibility tree of the rendered view.
@MainActor
enum InteractiveRegions {
    struct Region: CustomStringConvertible {
        var label: String
        var frame: CGRect
        var description: String { "\(label) \(Int(frame.width))x\(Int(frame.height))" }
    }

    /// The selectable rows of every native list in the view, at the size AppKit lays them out.
    static func tableRows<V: View>(_ view: V, size: CGSize) async -> [Region] {
        let (host, window) = await hosted(view, size: size)
        defer { window.orderOut(nil) }
        var rows: [Region] = []
        func visit(_ view: NSView) {
            if let table = view as? NSTableView {
                for row in 0..<table.numberOfRows {
                    rows.append(Region(label: "row \(row)", frame: table.rect(ofRow: row)))
                }
            }
            view.subviews.forEach(visit)
        }
        visit(host)
        return rows
    }

    static func measure<V: View>(_ view: V, size: CGSize, roles: Set<NSAccessibility.Role>) async -> [Region] {
        let (host, window) = await hosted(view, size: size)
        defer { window.orderOut(nil) }
        var found: [Region] = []
        func read(_ object: NSObject, _ key: String) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }
        func visit(_ object: NSObject) {
            if let role = read(object, "accessibilityRole") as? NSAccessibility.Role,
                roles.contains(role),
                let frame = (read(object, "accessibilityFrame") as? NSValue)?.rectValue
            {
                found.append(
                    Region(label: Self.text(of: object, read: read), frame: frame))
            }
            let children = read(object, "accessibilityChildren") as? [NSObject] ?? []
            children.forEach(visit)
        }
        visit(host)
        return found
    }

    private static func hosted<V: View>(_ view: V, size: CGSize) async -> (NSHostingView<some View>, NSWindow) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            await Task.yield()
            turnRunLoop()
        }
        return (host, window)
    }

    private static func text(of object: NSObject, read: (NSObject, String) -> Any?) -> String {
        for key in ["accessibilityLabel", "accessibilityValue", "accessibilityTitle"] {
            if let text = read(object, key) as? String, !text.isEmpty { return text }
        }
        return ""
    }

    private static func turnRunLoop() {
        RunLoop.current.run(mode: .default, before: Date())
    }
}

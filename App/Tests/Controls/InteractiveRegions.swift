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

    static func measure<V: View>(_ view: V, size: CGSize, roles: Set<NSAccessibility.Role>) async -> [Region] {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            await Task.yield()
            turnRunLoop()
        }
        var found: [Region] = []
        func visit(_ object: NSObject) {
            if let role = object.value(forKey: "accessibilityRole") as? NSAccessibility.Role,
                roles.contains(role),
                let frame = (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
            {
                found.append(
                    Region(label: object.value(forKey: "accessibilityLabel") as? String ?? "", frame: frame))
            }
            let children = object.value(forKey: "accessibilityChildren") as? [NSObject] ?? []
            children.forEach(visit)
        }
        visit(host)
        return found
    }

    private static func turnRunLoop() {
        RunLoop.current.run(mode: .default, before: Date())
    }
}

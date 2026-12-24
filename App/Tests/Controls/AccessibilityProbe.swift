import AppKit
import SwiftUI

@MainActor
final class AccessibilityProbe {
    struct Element: CustomStringConvertible {
        var role: String
        var label: String
        var value: String
        var frame: CGRect
        var description: String { "\(role) \"\(label)\" =\"\(value)\" \(frame)" }
    }

    private let host: NSHostingView<AnyView>
    private let window: NSWindow

    /// Hosts the view filling a window that can later be resized, as a user dragging the window edge would.
    init<V: View>(_ view: V, size: CGSize) async {
        let filling = view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        host = NSHostingView(rootView: AnyView(filling))
        window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        await settle()
    }

    /// The window's frame in the screen coordinates the elements' frames use.
    var bounds: CGRect { window.frame }

    func resize(to size: CGSize) async {
        window.setFrame(CGRect(origin: window.frame.origin, size: size), display: true)
        await settle()
    }

    func close() { window.orderOut(nil) }

    func elements() -> [Element] {
        var found: [Element] = []
        func read(_ object: NSObject, _ key: String) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }
        func visit(_ object: NSObject) {
            if let frame = (read(object, "accessibilityFrame") as? NSValue)?.rectValue {
                found.append(
                    Element(
                        role: (read(object, "accessibilityRole") as? String) ?? "",
                        label: (read(object, "accessibilityLabel") as? String) ?? "",
                        value: (read(object, "accessibilityValue") as? String) ?? "", frame: frame))
            }
            (read(object, "accessibilityChildren") as? [Any] ?? []).compactMap { $0 as? NSObject }.forEach(visit)
        }
        visit(host)
        return found
    }

    private static func turnRunLoop() { RunLoop.current.run(mode: .default, before: Date()) }

    private func settle() async {
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            await Task.yield()
            Self.turnRunLoop()
        }
    }
}

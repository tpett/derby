import AppKit
import SwiftUI

/// A view hosted in an off-screen window for the length of one measurement, torn down when it ends.
@MainActor
final class HostedWindow {
    let host: NSHostingView<AnyView>
    let window: NSWindow
    private(set) var isClosed = false

    private static let settledPasses = 3
    private static let passLimit = 400

    private init(host: NSHostingView<AnyView>, window: NSWindow) {
        self.host = host
        self.window = window
    }

    static func with<V: View, R>(
        _ view: V, size: CGSize, styleMask: NSWindow.StyleMask = .borderless, lightAppearance: Bool = false,
        _ body: (HostedWindow) async throws -> R
    ) async rethrows -> R {
        let hosted = await open(view, size: size, styleMask: styleMask, lightAppearance: lightAppearance)
        defer { hosted.close() }
        return try await body(hosted)
    }

    private static func open<V: View>(
        _ view: V, size: CGSize, styleMask: NSWindow.StyleMask, lightAppearance: Bool
    ) async -> HostedWindow {
        // SwiftUI builds its accessibility elements only once the process reports an assistive client.
        for name in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            NSApp.accessibilitySetOverrideValue(true, forAttribute: NSAccessibility.Attribute(rawValue: name))
        }
        let host = NSHostingView(rootView: AnyView(view))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: styleMask, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        if lightAppearance { window.appearance = NSAppearance(named: .aqua) }
        window.contentView = host
        window.orderFront(nil)
        let hosted = HostedWindow(host: host, window: window)
        await hosted.settle()
        return hosted
    }

    /// Passes of layout, display and main-actor work until the view tree's geometry stops changing.
    func settle(until extra: (() -> Bool)? = nil) async {
        var previous = 0
        var steady = 0
        for _ in 0..<Self.passLimit {
            pass()
            await Task.yield()
            let signature = geometrySignature()
            steady = signature == previous && extra?() ?? true ? steady + 1 : 0
            previous = signature
            if steady >= Self.settledPasses { return }
        }
    }

    func pass() {
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        RunLoop.current.run(mode: .default, before: Date())
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        window.contentView = nil
        window.orderOut(nil)
        window.close()
    }

    private func geometrySignature() -> Int {
        var hasher = Hasher()
        func visit(_ view: NSView) {
            hasher.combine(ObjectIdentifier(view))
            hasher.combine(view.frame.origin.x)
            hasher.combine(view.frame.origin.y)
            hasher.combine(view.frame.width)
            hasher.combine(view.frame.height)
            hasher.combine(view.isHidden)
            view.subviews.forEach(visit)
        }
        visit(host)
        return hasher.finalize()
    }
}

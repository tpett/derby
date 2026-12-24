import AppKit
import SwiftUI

private final class OffscreenWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A view hosted in an off-screen window for the length of one measurement, torn down when it ends.
@MainActor
final class HostedWindow {
    let host: NSHostingView<AnyView>
    let window: NSWindow
    private(set) var isClosed = false

    private static let settledPasses = 3
    private static let passLimit = 100

    private init(host: NSHostingView<AnyView>, window: NSWindow) {
        self.host = host
        self.window = window
    }

    static func with<V: View, R>(
        _ view: V, size: CGSize, styleMask: NSWindow.StyleMask = .borderless, lightAppearance: Bool = false,
        isKey: Bool = false, _ body: (HostedWindow) async throws -> R
    ) async rethrows -> R {
        let hosted = await open(
            view, size: size, styleMask: styleMask, lightAppearance: lightAppearance, isKey: isKey)
        defer { hosted.close() }
        return try await body(hosted)
    }

    private static func open<V: View>(
        _ view: V, size: CGSize, styleMask: NSWindow.StyleMask, lightAppearance: Bool, isKey: Bool
    ) async -> HostedWindow {
        // SwiftUI builds its accessibility elements only once the process reports an assistive client.
        for name in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            NSApp.accessibilitySetOverrideValue(true, forAttribute: NSAccessibility.Attribute(rawValue: name))
        }
        let host = NSHostingView(rootView: AnyView(view))
        host.frame = CGRect(origin: .zero, size: size)
        let window = OffscreenWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: styleMask, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        if lightAppearance { window.appearance = NSAppearance(named: .aqua) }
        window.contentView = host
        if isKey { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil) }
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

    func sendKey(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
            else { return }
            if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
    }

    func pressReturn() { sendKey("\r", keyCode: 36) }

    func textFields() -> [NSTextField] {
        func fields(in view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? view.subviews.flatMap(fields)
        }
        return fields(in: host)
    }

    /// The editable field SwiftUI exposes under this accessibility label, matched by where its element sits on screen.
    func textField(labelled label: String) -> NSTextField? {
        guard let element = AccessibilityTree.elements(in: host).first(where: { $0.label == label }) else { return nil }
        let center = CGPoint(x: element.frame.midX, y: element.frame.midY)
        return textFields().first { field in
            let frame = field.window?.convertToScreen(field.convert(field.bounds, to: nil)) ?? .zero
            return frame.contains(center)
        }
    }

    /// The field whose editor holds keyboard focus, if a text field has it.
    var focusedTextField: NSTextField? {
        (window.firstResponder as? NSTextView).flatMap { $0.delegate as? NSTextField }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        window.makeFirstResponder(nil)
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

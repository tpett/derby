import AppKit

/// A window for hosting a view in a test that can never reach a display, take focus from the user's app or be
/// tiled: a non-activating panel, transparent, far off every display, below normal windows, hidden from window
/// cycling and Mission Control. Rendering reads the view hierarchy, so none of this changes what a test sees.
final class QuietWindow: NSPanel {
    private let allowsKey: Bool

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Tests that drive first-responder state or key events ask for `allowsKey`; the panel still never activates the app.
    init(size: CGSize, styleMask: NSWindow.StyleMask = [.borderless], allowsKey: Bool = false) {
        self.allowsKey = allowsKey
        super.init(
            contentRect: CGRect(origin: Self.home, size: size),
            styleMask: styleMask.union(.nonactivatingPanel), backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        alphaValue = 0
        level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        canHide = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .stationary, .fullScreenNone]
    }

    private static let home = CGPoint(x: -20_000, y: -20_000)

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// SwiftUI centers and resizes the windows it hosts in; the panel keeps its place off every display.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(CGRect(origin: Self.home, size: frameRect.size), display: flag)
    }

    override func setFrame(_ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool) {
        super.setFrame(CGRect(origin: Self.home, size: frameRect.size), display: displayFlag, animate: false)
    }

    override func setFrameOrigin(_ point: NSPoint) { super.setFrameOrigin(Self.home) }

    /// AppKit keeps sheets on a display even when their parent is not; they stay transparent and unanimated.
    override func beginSheet(
        _ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        sheetWindow.alphaValue = 0
        sheetWindow.animationBehavior = .none
        sheetWindow.ignoresMouseEvents = true
        super.beginSheet(sheetWindow, completionHandler: handler)
    }

    override func center() { super.setFrameOrigin(Self.home) }

    /// Orders the window in without activating the app.
    func show() {
        orderFront(nil)
        if allowsKey { makeKey() }
    }
}

import AppKit
import ProjectorCore

final class ProjectorWindow: NSWindow {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
    }
}

final class ProjectorView: NSView {
    var caption = ""
    var hidesPointer = true
    private var pointerHidden = false

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { setPointerHidden(hidesPointer) }
    override func mouseExited(with event: NSEvent) { setPointerHidden(false) }

    func setPointerHidden(_ hide: Bool) {
        guard hide != pointerHidden else { return }
        pointerHidden = hide
        if hide { NSCursor.hide() } else { NSCursor.unhide() }
        SpikeLog.shared.evt("cursor \(hide ? "hidden" : "shown")")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.2, alpha: 1).setFill()
        bounds.fill()
        NSColor.white.setStroke()
        let frame = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        frame.lineWidth = 2
        frame.stroke()
        let text = NSAttributedString(
            string: caption,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 28, weight: .medium), .foregroundColor: NSColor.white,
            ])
        text.draw(in: bounds.insetBy(dx: 40, dy: 40))
    }
}

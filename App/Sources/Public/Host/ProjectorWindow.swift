import AppKit
import CoreGraphics
import SwiftUI

/// The one place the M0.5b window verdict lands: change `chosen` to switch the whole product.
enum ProjectorWindowMode {
    case borderless
    case nativeFullScreen

    /// The documented default from the M0.5a harness; the hardware verdict (M0.5b) is still pending.
    static let chosen = ProjectorWindowMode.borderless

    @MainActor
    func apply(to window: NSWindow, frame: CGRect) {
        switch self {
        case .borderless:
            window.styleMask = [.borderless]
            window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
            window.setFrame(frame, display: true)
        case .nativeFullScreen:
            window.styleMask = [.titled, .closable, .resizable]
            window.collectionBehavior = [.fullScreenPrimary]
            window.setFrame(frame, display: true)
            if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        }
    }
}

final class ProjectorNSWindow: NSWindow {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

final class ProjectorHostingView<Content: View>: NSHostingView<Content> {
    let pointer = PointerHider(hide: { NSCursor.hide() }, show: { NSCursor.unhide() })

    override func updateTrackingAreas() {
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { pointer.setInside(true) }
    override func mouseExited(with event: NSEvent) { pointer.setInside(false) }
}

@MainActor
final class AppKitProjectorDriver: NSObject, ProjectorWindowDriving, NSWindowDelegate {
    var makeContent: (() -> NSView)?
    var onClosedByUser: (() -> Void)?
    var onEscape: (() -> Void)?
    var onTerminate: (() -> Void)?

    private var window: ProjectorNSWindow?
    private var closing = false
    private var lifecycle: AppLifecycleObserver?

    override init() {
        super.init()
        lifecycle = AppLifecycleObserver(
            onResign: { [weak self] in self?.releasePointer() },
            onActivate: { [weak self] in self?.restorePointer() },
            onTerminate: { [weak self] in self?.onTerminate?() })
    }

    func show(on screen: ProjectorScreen, frame: CGRect) {
        let window = window ?? makeWindow()
        let target = ProjectorPlan.show(screen: screen, frame: frame)
        if let move = ProjectorPlanner.repositioning(windowFrame: window.isVisible ? window.frame : nil, for: target) {
            ProjectorWindowMode.chosen.apply(to: window, frame: move)
        }
        window.orderFrontRegardless()
        window.makeKey()
    }

    func hide() {
        releasePointer()
        window?.orderOut(nil)
    }

    func close() {
        releasePointer()
        closing = true
        window?.close()
        window = nil
        closing = false
    }

    func windowWillClose(_ notification: Notification) {
        releasePointer()
        guard !closing else { return }
        window = nil
        onClosedByUser?()
    }

    private func releasePointer() {
        (window?.contentView as? any PointerReleasing)?.setPointerInside(false)
    }

    private func restorePointer() {
        guard let window, window.isVisible else { return }
        (window.contentView as? any PointerReleasing)?.setPointerInside(window.frame.contains(NSEvent.mouseLocation))
    }

    private func makeWindow() -> ProjectorNSWindow {
        let window = ProjectorNSWindow(
            contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.appearance = AppAppearance.light
        window.backgroundColor = .black
        window.delegate = self
        window.onEscape = { [weak self] in self?.onEscape?() }
        window.contentView = makeContent?()
        self.window = window
        return window
    }
}

@MainActor
private protocol PointerReleasing {
    func setPointerInside(_ inside: Bool)
}

extension ProjectorHostingView: PointerReleasing {
    func setPointerInside(_ inside: Bool) { pointer.setInside(inside) }
}

struct SystemDisplayEnvironment: ProjectorDisplayEnvironment {
    func screens() -> [ProjectorScreen] {
        let all = NSScreen.screens
        return all.compactMap { screen in
            guard let uuid = Self.uuid(of: screen) else { return nil }
            return ProjectorScreen(
                uuid: uuid, name: screen.localizedName, frame: screen.frame, isMain: screen == all.first,
                scale: screen.backingScaleFactor)
        }
    }

    func isMirroring() -> Bool {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).contains { CGDisplayIsInMirrorSet($0) != 0 }
    }

    private static func uuid(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let cf = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
            let string = CFUUIDCreateString(nil, cf) as String?
        else { return nil }
        return string
    }
}

extension ProjectorHost {
    static func live(session: EventSession) -> ProjectorHost {
        let driver = AppKitProjectorDriver()
        let host = ProjectorHost(
            environment: SystemDisplayEnvironment(), store: ProjectorDisplayStore(),
            sleep: ActivitySleepBlocker(), driver: driver)
        driver.makeContent = { [unowned host] in
            ProjectorHostingView(rootView: PublicWindowRoot(host: host, session: session).appDefaultFont())
        }
        driver.onClosedByUser = { [weak host] in host?.windowClosedByUser() }
        driver.onEscape = { [weak host] in host?.close() }
        driver.onTerminate = { [weak host] in host?.appWillTerminate() }
        let changed: @Sendable (Notification) -> Void = { [weak host] _ in
            MainActor.assumeIsolated { host?.screenParametersChanged() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: changed)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: changed)
        return host
    }
}

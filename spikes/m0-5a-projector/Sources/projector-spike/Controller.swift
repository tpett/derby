import AppKit
import ProjectorCore

final class DefaultsStorage: ScreenStorage {
    private let defaults = UserDefaults.standard
    func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    func set(_ value: String?, forKey key: String) { defaults.set(value, forKey: key) }
}

enum Mode: String { case borderless, nativeFullScreen }

final class Controller: NSObject, NSWindowDelegate {
    let store = RememberedScreenStore(storage: DefaultsStorage())
    let sleep = SleepAssertions()
    var hidesPointer = true

    private var window: ProjectorWindow?
    private var view: ProjectorView?
    private var mode: Mode?
    private var suspended = false

    var isOpen: Bool { window != nil }

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        for name in [
            NSWindow.didChangeScreenNotification, NSWindow.didChangeScreenProfileNotification,
            NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ] {
            center.addObserver(self, selector: #selector(windowEvent(_:)), name: name, object: nil)
        }
    }

    func logSnapshot(_ why: String) {
        SpikeLog.shared.evt("\(why) \(environmentSummary())")
        for (index, entry) in currentScreens().enumerated() {
            SpikeLog.shared.evt("  screen[\(index)] \(describe(entry.info))")
        }
        SpikeLog.shared.evt(
            "  resolution \(resolveScreen(remembered: store.remembered, in: currentScreens().map(\.info)))")
    }

    @objc private func screenParametersChanged(_ note: Notification) {
        logSnapshot("didChangeScreenParameters")
        reconcile()
    }

    @objc private func windowEvent(_ note: Notification) {
        guard let w = note.object as? NSWindow, w === window else { return }
        let screen = w.screen.flatMap(displayUUID(of:))?.uuid ?? "none"
        SpikeLog.shared.evt("window \(note.name.rawValue) frame=\(w.frame) screen=\(screen) visible=\(w.isVisible)")
    }

    func open(_ mode: Mode, on id: DisplayID) {
        close()
        guard let entry = currentScreens().first(where: { $0.info.id == id }) else {
            SpikeLog.shared.evt("open refused: screen \(id.uuid) not present")
            return
        }
        store.remember(id)
        self.mode = mode
        suspended = false
        let frame = borderlessFrame(for: entry.info)
        let win: ProjectorWindow
        switch mode {
        case .borderless:
            win = ProjectorWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
            win.setFrame(frame, display: true)
        case .nativeFullScreen:
            win = ProjectorWindow(
                contentRect: NSRect(x: frame.midX - 400, y: frame.midY - 300, width: 800, height: 600),
                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            win.collectionBehavior = [.fullScreenPrimary]
        }
        let content = ProjectorView(frame: NSRect(origin: .zero, size: frame.size))
        content.hidesPointer = hidesPointer
        content.caption = "Derby projector spike M0.5a\nmode: \(mode.rawValue)\n\(describe(entry.info))\nEsc closes"
        win.contentView = content
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.onEscape = { [weak self] in self?.close() }
        window = win
        view = content
        sleep.setActivity(sleepActivityWanted)
        sleep.setIOPM(sleepIOPMWanted)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(content)
        NSApp.activate(ignoringOtherApps: true)
        SpikeLog.shared.evt("opened \(mode.rawValue) on \(describe(entry.info)) frame=\(win.frame)")
        if mode == .nativeFullScreen { win.toggleFullScreen(nil) }
    }

    var sleepActivityWanted = false
    var sleepIOPMWanted = false

    func close() {
        guard let win = window else { return }
        view?.setPointerHidden(false)
        window = nil
        view = nil
        mode = nil
        win.delegate = nil
        win.close()
        sleep.releaseAll()
        SpikeLog.shared.evt("closed projector window")
    }

    func setHidesPointer(_ on: Bool) {
        hidesPointer = on
        view?.hidesPointer = on
        if !on { view?.setPointerHidden(false) }
    }

    func windowWillClose(_ notification: Notification) {
        if let w = notification.object as? NSWindow, w === window {
            view?.setPointerHidden(false)
            window = nil
            view = nil
            mode = nil
            sleep.releaseAll()
            SpikeLog.shared.evt("projector window closed by user")
        }
    }

    private func reconcile() {
        guard let win = window, mode == .borderless else { return }
        let screens = currentScreens().map(\.info)
        switch resolveScreen(remembered: store.remembered, in: screens) {
        case .remembered(let info):
            if suspended {
                suspended = false
                SpikeLog.shared.evt("reconcile: remembered screen is back, restoring window")
            }
            move(win, to: info, label: "reconcile remembered")
            win.orderFront(nil)
        case .fallback(let info, let missing):
            SpikeLog.shared.evt("reconcile: remembered \(missing?.uuid ?? "-") missing; falling back to \(info.name)")
            suspended = false
            move(win, to: info, label: "reconcile fallback")
            win.orderFront(nil)
        case .unavailable(let missing):
            SpikeLog.shared.evt("reconcile: no projector screen (missing \(missing?.uuid ?? "-")); hiding window")
            view?.setPointerHidden(false)
            suspended = true
            win.orderOut(nil)
        }
    }

    private func move(_ win: NSWindow, to info: ScreenInfo, label: String) {
        if let target = borderlessRepositioning(windowFrame: win.frame, on: info) {
            win.setFrame(target, display: true)
            SpikeLog.shared.evt("\(label): moved window to \(target)")
        } else {
            SpikeLog.shared.evt("\(label): window already matches \(info.name)")
        }
    }
}

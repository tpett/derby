import AppKit
import ProjectorCore

final class ControlWindowDelegate: NSObject, NSApplicationDelegate {
    let controller: Controller
    private var window: NSWindow!
    private let popup = NSPopUpButton()
    private let logView = NSTextView()
    private var ids: [DisplayID] = []

    init(controller: Controller) { self.controller = controller }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SpikeLog.shared.onLine = { [weak self] line in
            guard let self else { return }
            self.logView.textStorage?.append(
                NSAttributedString(
                    string: line + "\n",
                    attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                        .foregroundColor: NSColor.textColor,
                    ]))
            self.logView.scrollToEndOfDocument(nil)
        }
        buildWindow()
        controller.logSnapshot("launch")
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { controller.close() }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private func check(_ title: String, on: Bool, _ action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: action)
        b.state = on ? .on : .off
        return b
    }

    private func buildWindow() {
        let scroll = NSScrollView()
        scroll.documentView = logView
        scroll.hasVerticalScroller = true
        logView.isEditable = false
        logView.autoresizingMask = [.width]
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true

        let buttons = NSStackView(views: [
            button("Open borderless", #selector(openBorderless)),
            button("Open native full screen", #selector(openNative)),
            button("Close projector", #selector(closeProjector)),
            button("Forget remembered", #selector(forget)),
            button("Log snapshot", #selector(snapshot)),
        ])
        let stack = NSStackView(views: [
            NSTextField(labelWithString: "Projector screen (remembered by UUID):"), popup, buttons,
            check("Hide pointer over projector window", on: true, #selector(togglePointer(_:))),
            check("Hold ProcessInfo activity while open", on: false, #selector(toggleActivity(_:))),
            check("Hold IOPMAssertion while open", on: false, #selector(toggleIOPM(_:))),
            scroll,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 760, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Projector spike M0.5a (control)"
        window.contentView = stack
        stack.widthAnchor.constraint(equalToConstant: 760).isActive = true
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        window.setContentSize(stack.fittingSize)
        window.makeKeyAndOrderFront(nil)
        refresh()
    }

    @objc private func refresh() {
        let entries = currentScreens()
        let chosen = ids.isEmpty ? nil : selectedID()
        ids = entries.map(\.info.id)
        popup.removeAllItems()
        popup.addItems(withTitles: entries.map { describe($0.info) })
        let preferred: DisplayID?
        switch resolveScreen(remembered: chosen ?? controller.store.remembered, in: entries.map(\.info)) {
        case .remembered(let info), .fallback(let info, _): preferred = info.id
        case .unavailable: preferred = nil
        }
        if let preferred, let index = ids.firstIndex(of: preferred) { popup.selectItem(at: index) }
    }

    private func selectedID() -> DisplayID? {
        popup.indexOfSelectedItem >= 0 && popup.indexOfSelectedItem < ids.count ? ids[popup.indexOfSelectedItem] : nil
    }

    @objc private func openBorderless() { if let id = selectedID() { controller.open(.borderless, on: id) } }
    @objc private func openNative() { if let id = selectedID() { controller.open(.nativeFullScreen, on: id) } }
    @objc private func closeProjector() { controller.close() }
    @objc private func forget() {
        controller.store.forget()
        SpikeLog.shared.evt("forgot remembered screen")
    }
    @objc private func snapshot() { controller.logSnapshot("snapshot") }
    @objc private func togglePointer(_ sender: NSButton) { controller.setHidesPointer(sender.state == .on) }
    @objc private func toggleActivity(_ sender: NSButton) {
        controller.sleepActivityWanted = sender.state == .on
        if controller.isOpen { controller.sleep.setActivity(sender.state == .on) }
    }
    @objc private func toggleIOPM(_ sender: NSButton) {
        controller.sleepIOPMWanted = sender.state == .on
        if controller.isOpen { controller.sleep.setIOPM(sender.state == .on) }
    }
}

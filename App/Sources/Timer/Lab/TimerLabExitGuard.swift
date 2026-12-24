import AppKit
import SwiftUI

@MainActor
final class TimerLabExitGuard {
    private let model: TimerLabModel
    private let finishTermination: (Bool) -> Void
    private let finishClose: (Bool) -> Void

    init(model: TimerLabModel, finishTermination: @escaping (Bool) -> Void, finishClose: @escaping (Bool) -> Void) {
        self.model = model
        self.finishTermination = finishTermination
        self.finishClose = finishClose
    }

    func shouldTerminate() -> NSApplication.TerminateReply {
        guard model.isDirty else { return .terminateNow }
        model.requestExit(finishTermination)
        return .terminateLater
    }

    func shouldClose() -> Bool {
        guard model.isDirty else { return true }
        model.requestExit(finishClose)
        return false
    }
}

/// Stands in for the window's and the app's delegates while the Lab is open, asks the Lab first, and
/// hands every other message to the delegate it replaced.
private final class ExitDelegateProxy: NSObject, NSWindowDelegate, NSApplicationDelegate {
    let exit: TimerLabExitGuard
    weak var window: NSWindow?
    private(set) weak var originalWindowDelegate: (any NSWindowDelegate)?
    private(set) weak var originalAppDelegate: (any NSApplicationDelegate)?

    @MainActor
    init(model: TimerLabModel, window: NSWindow) {
        self.window = window
        originalWindowDelegate = window.delegate
        originalAppDelegate = NSApp.delegate
        var proxy: ExitDelegateProxy?
        exit = TimerLabExitGuard(
            model: model,
            finishTermination: { NSApp.reply(toApplicationShouldTerminate: $0) },
            finishClose: { if $0 { proxy?.window?.close() } })
        super.init()
        proxy = self
    }

    @MainActor
    func install() {
        window?.delegate = self
        NSApp.delegate = self
    }

    @MainActor
    func uninstall() {
        if window?.delegate === self { window?.delegate = originalWindowDelegate }
        if NSApp.delegate === self { NSApp.delegate = originalAppDelegate }
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || forwardTarget(for: selector) != nil
    }

    override func forwardingTarget(for selector: Selector!) -> Any? { forwardTarget(for: selector) }

    private func forwardTarget(for selector: Selector) -> AnyObject? {
        for candidate in [originalWindowDelegate as AnyObject?, originalAppDelegate as AnyObject?]
        where candidate?.responds(to: selector) == true { return candidate }
        return nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        MainActor.assumeIsolated {
            exit.shouldClose() && (originalWindowDelegate?.windowShouldClose?(sender) ?? true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let reply = exit.shouldTerminate()
            guard reply == .terminateNow else { return reply }
            return originalAppDelegate?.applicationShouldTerminate?(sender) ?? .terminateNow
        }
    }
}

struct TimerLabExitGuardInstaller: NSViewRepresentable {
    let model: TimerLabModel

    final class Coordinator {
        fileprivate var proxy: ExitDelegateProxy?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            guard coordinator.proxy == nil, let sheet = view.window else { return }
            let target = sheet.sheetParent ?? sheet
            let proxy = ExitDelegateProxy(model: model, window: target)
            proxy.install()
            coordinator.proxy = proxy
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        MainActor.assumeIsolated { coordinator.proxy?.uninstall() }
    }
}

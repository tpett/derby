import AppKit

@testable import DerbyApp

@MainActor
final class FakeExitModel: ExitGuardedModel {
    var isDirty: Bool
    private(set) var requests = 0
    private var completions: [(Bool) -> Void] = []

    init(dirty: Bool = true) { isDirty = dirty }

    func requestExit(_ completion: @escaping (Bool) -> Void) {
        requests += 1
        guard isDirty else { return completion(true) }
        completions.append(completion)
    }

    func answer(_ allowed: Bool) {
        if allowed { isDirty = false }
        let pending = completions
        completions = []
        for completion in pending { completion(allowed) }
    }
}

@MainActor
final class FakeAppSlot: AppDelegateSlot {
    var delegate: (any NSApplicationDelegate)?
}

@MainActor
final class StubWindowDelegate: NSObject, NSWindowDelegate {
    var allowsClose = true
    private(set) var resizes = 0

    func windowShouldClose(_ sender: NSWindow) -> Bool { allowsClose }
    func windowDidResize(_ notification: Notification) { resizes += 1 }
}

@MainActor
final class StubAppDelegate: NSObject, NSApplicationDelegate {
    var reply = NSApplication.TerminateReply.terminateNow
    private(set) var asked = 0

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        asked += 1
        return reply
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { false }
}

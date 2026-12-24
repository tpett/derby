import AppKit

@MainActor
final class TimerLabExitGuard {
    init(model: TimerLabModel, finishTermination: @escaping (Bool) -> Void, finishClose: @escaping (Bool) -> Void) {}

    func shouldTerminate() -> NSApplication.TerminateReply { .terminateNow }
    func shouldClose() -> Bool { true }
}

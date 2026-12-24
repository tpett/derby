import Foundation

public struct TimerScheduledTask {
    private let cancelAction: @MainActor () -> Void

    public init(cancel: @escaping @MainActor () -> Void) {
        cancelAction = cancel
    }

    @MainActor public func cancel() { cancelAction() }
}

/// Runs `action` once after a delay. Tests inject a scheduler they advance by hand.
@MainActor
public protocol TimerScheduler {
    func schedule(
        afterSeconds seconds: Int, _ action: @escaping @MainActor () async -> Void
    ) -> TimerScheduledTask
}

public struct LiveTimerScheduler: TimerScheduler {
    public init() {}

    public func schedule(
        afterSeconds seconds: Int, _ action: @escaping @MainActor () async -> Void
    ) -> TimerScheduledTask {
        let task = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            await action()
        }
        return TimerScheduledTask { task.cancel() }
    }
}

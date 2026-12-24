import AppKit

/// Reports app deactivation, activation and termination, from an injectable notification center.
@MainActor
final class AppLifecycleObserver {
    private final class Tokens: @unchecked Sendable {
        let center: NotificationCenter
        var values: [any NSObjectProtocol] = []

        init(center: NotificationCenter) { self.center = center }

        deinit {
            for token in values { center.removeObserver(token) }
        }
    }

    private let tokens: Tokens

    init(
        center: NotificationCenter = .default, onResign: @escaping @MainActor () -> Void,
        onActivate: @escaping @MainActor () -> Void, onTerminate: @escaping @MainActor () -> Void
    ) {
        tokens = Tokens(center: center)
        let handlers: [(Notification.Name, @MainActor () -> Void)] = [
            (NSApplication.didResignActiveNotification, onResign),
            (NSApplication.didBecomeActiveNotification, onActivate),
            (NSApplication.willTerminateNotification, onTerminate),
        ]
        for (name, handler) in handlers {
            tokens.values.append(
                center.addObserver(forName: name, object: nil, queue: nil) { _ in
                    MainActor.assumeIsolated { handler() }
                })
        }
    }
}

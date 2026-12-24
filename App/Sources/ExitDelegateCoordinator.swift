import AppKit
import SwiftUI

@MainActor
protocol ExitGuardedModel: AnyObject {
    var isDirty: Bool { get }
    func requestExit(_ completion: @escaping (Bool) -> Void)
}

struct ExitRegistration: Hashable {
    let id = UUID()
}

@MainActor
enum ExitDecisions {
    private struct Weak {
        weak var model: (any ExitGuardedModel)?
    }

    static func resolve(_ models: [any ExitGuardedModel], completion: @escaping (Bool) -> Void) {
        guard let index = models.firstIndex(where: \.isDirty) else { return completion(true) }
        let rest = models[(index + 1)...].map { Weak(model: $0) }
        models[index].requestExit { allowed in
            guard allowed else { return completion(false) }
            resolve(rest.compactMap(\.model), completion: completion)
        }
    }
}

@MainActor
protocol AppDelegateSlot: AnyObject {
    var delegate: (any NSApplicationDelegate)? { get set }
}

@MainActor
final class NSApplicationSlot: AppDelegateSlot {
    var delegate: (any NSApplicationDelegate)? {
        get { NSApp.delegate }
        set { NSApp.delegate = newValue }
    }
}

@MainActor
final class ExitDelegateCoordinator {
    static let shared = ExitDelegateCoordinator()

    private struct Registration {
        let token: ExitRegistration
        weak var model: (any ExitGuardedModel)?
        weak var window: NSWindow?
    }

    private struct InstalledWindow {
        weak var window: NSWindow?
        weak var original: (any NSWindowDelegate)?
    }

    private let appSlot: any AppDelegateSlot
    private let replyToTermination: (Bool) -> Void
    private let closeWindow: (NSWindow) -> Void
    private var registrations: [Registration] = []
    private var installedWindows: [ObjectIdentifier: InstalledWindow] = [:]
    private var originalAppDelegate: (any NSApplicationDelegate)?
    private var isAppInstalled = false
    private var proxy: DelegateProxy?

    init(
        appSlot: any AppDelegateSlot = NSApplicationSlot(),
        replyToTermination: @escaping (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) },
        closeWindow: @escaping (NSWindow) -> Void = { $0.close() }
    ) {
        self.appSlot = appSlot
        self.replyToTermination = replyToTermination
        self.closeWindow = closeWindow
    }

    var registrationCount: Int { registrations.count }

    func register(_ model: any ExitGuardedModel, in window: NSWindow) -> ExitRegistration {
        let token = ExitRegistration()
        registrations.append(Registration(token: token, model: model, window: window))
        reconcile()
        return token
    }

    func unregister(_ token: ExitRegistration) {
        registrations.removeAll { $0.token == token }
        reconcile()
    }

    private func reconcile() {
        registrations.removeAll { $0.model == nil || $0.window == nil }
        let needed = Set(registrations.compactMap { $0.window.map(ObjectIdentifier.init) })
        for registration in registrations {
            guard let window = registration.window, installedWindows[ObjectIdentifier(window)] == nil else {
                continue
            }
            let delegate = delegateProxy
            installedWindows[ObjectIdentifier(window)] = InstalledWindow(window: window, original: window.delegate)
            window.delegate = delegate
        }
        for (key, installed) in installedWindows where !needed.contains(key) {
            if let window = installed.window, window.delegate === proxy { window.delegate = installed.original }
            installedWindows[key] = nil
        }
        if registrations.isEmpty, isAppInstalled {
            if appSlot.delegate === proxy { appSlot.delegate = originalAppDelegate }
            originalAppDelegate = nil
            isAppInstalled = false
            proxy = nil
        } else if !registrations.isEmpty, !isAppInstalled {
            originalAppDelegate = appSlot.delegate
            appSlot.delegate = delegateProxy
            isAppInstalled = true
        }
        proxy?.forwardTargets =
            installedWindows.values.compactMap(\.original) + [originalAppDelegate].compactMap { $0 }
    }

    private var delegateProxy: DelegateProxy {
        if let proxy { return proxy }
        let made = DelegateProxy(coordinator: self)
        proxy = made
        return made
    }

    private func models(in window: NSWindow?) -> [any ExitGuardedModel] {
        registrations.compactMap { registration in
            guard window == nil || registration.window === window else { return nil }
            return registration.model
        }
    }

    fileprivate func shouldClose(_ window: NSWindow) -> Bool {
        reconcile()
        let original = installedWindows[ObjectIdentifier(window)]?.original
        let asked = models(in: window)
        guard asked.contains(where: \.isDirty) else { return original?.windowShouldClose?(window) ?? true }
        ExitDecisions.resolve(asked) { [weak self, weak window, weak original] allowed in
            guard allowed, let self, let window, original?.windowShouldClose?(window) ?? true else { return }
            closeWindow(window)
        }
        return false
    }

    fileprivate func shouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        reconcile()
        let original = originalAppDelegate
        let asked = models(in: nil)
        guard asked.contains(where: \.isDirty) else {
            return original?.applicationShouldTerminate?(app) ?? .terminateNow
        }
        ExitDecisions.resolve(asked) { [weak self, weak original] allowed in
            guard let self else { return }
            guard allowed else { return replyToTermination(false) }
            switch original?.applicationShouldTerminate?(app) ?? .terminateNow {
            case .terminateNow: replyToTermination(true)
            case .terminateCancel: replyToTermination(false)
            case .terminateLater: break
            @unknown default: replyToTermination(false)
            }
        }
        return .terminateLater
    }
}

private final class DelegateProxy: NSObject, NSWindowDelegate, NSApplicationDelegate {
    private weak var coordinator: ExitDelegateCoordinator?
    nonisolated(unsafe) var forwardTargets: [AnyObject] = []

    @MainActor
    init(coordinator: ExitDelegateCoordinator) {
        self.coordinator = coordinator
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || forwardTarget(for: selector) != nil
    }

    override func forwardingTarget(for selector: Selector!) -> Any? { forwardTarget(for: selector) }

    private func forwardTarget(for selector: Selector) -> AnyObject? {
        forwardTargets.first { $0.responds(to: selector) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        MainActor.assumeIsolated { coordinator?.shouldClose(sender) ?? true }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { coordinator?.shouldTerminate(sender) ?? .terminateNow }
    }
}

private struct ExitCoordinatorKey: EnvironmentKey {
    static let defaultValue: ExitDelegateCoordinator? = nil
}

extension EnvironmentValues {
    var exitCoordinator: ExitDelegateCoordinator? {
        get { self[ExitCoordinatorKey.self] }
        set { self[ExitCoordinatorKey.self] = newValue }
    }
}

struct ExitGuardInstaller: NSViewRepresentable {
    let model: any ExitGuardedModel

    final class Holder {
        var registration: ExitRegistration?
        var coordinator: ExitDelegateCoordinator?
        var isDismantled = false
    }

    func makeCoordinator() -> Holder { Holder() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let holder = context.coordinator
        let exit = context.environment.exitCoordinator ?? .shared
        DispatchQueue.main.async {
            guard holder.registration == nil, !holder.isDismantled, let window = view.window else { return }
            holder.coordinator = exit
            holder.registration = exit.register(model, in: window.sheetParent ?? window)
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Holder) {
        coordinator.isDismantled = true
        MainActor.assumeIsolated {
            if let registration = coordinator.registration { coordinator.coordinator?.unregister(registration) }
        }
    }
}

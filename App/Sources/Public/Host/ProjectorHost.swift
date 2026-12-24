import CoreGraphics
import Foundation
import Observation

protocol ProjectorDisplayEnvironment {
    func screens() -> [ProjectorScreen]
    func isMirroring() -> Bool
}

@MainActor
protocol ProjectorWindowDriving: AnyObject {
    func show(on screen: ProjectorScreen, frame: CGRect)
    func hide()
    func close()
}

protocol SleepBlocker: AnyObject {
    func begin()
    func end()
}

protocol ActivityProviding {
    func beginActivity(options: ProcessInfo.ActivityOptions, reason: String) -> any NSObjectProtocol
    func endActivity(_ activity: any NSObjectProtocol)
}

extension ProcessInfo: ActivityProviding {}

/// The sleep mechanism chosen in M0.5b is this one class; an `IOPMAssertion` variant would
/// replace it behind `SleepBlocker`.
final class ActivitySleepBlocker: SleepBlocker {
    private let process: any ActivityProviding
    private var activity: (any NSObjectProtocol)?

    init(process: any ActivityProviding = ProcessInfo.processInfo) {
        self.process = process
    }

    func begin() {
        guard activity == nil else { return }
        activity = process.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "Derby public screen is open")
    }

    func end() {
        guard let held = activity else { return }
        process.endActivity(held)
        activity = nil
    }
}

@MainActor
protocol SettleScheduling {
    /// Runs `action` once after `delay`. The returned closure cancels it.
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void
}

struct DispatchSettleScheduler: SettleScheduling {
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
}

/// Keeps the global hide count balanced: only one hide is ever outstanding.
final class PointerHider {
    private let hide: () -> Void
    private let show: () -> Void
    private var hidden = false

    init(hide: @escaping () -> Void, show: @escaping () -> Void) {
        self.hide = hide
        self.show = show
    }

    func setInside(_ inside: Bool) {
        guard inside != hidden else { return }
        hidden = inside
        if inside { hide() } else { show() }
    }

    func release() { setInside(false) }
}

/// Decides where the public window belongs and tells its driver. The race never waits on it.
@MainActor @Observable
final class ProjectorHost {
    /// How long the screen list must stay quiet before the window is shown or moved, in case an AirPlay
    /// display posts bursts of screen-parameter notifications. Bursts are unverified.
    static let settleInterval: TimeInterval = 1

    private(set) var isOpen = false
    private(set) var plan = ProjectorPlan.closed
    private(set) var screens: [ProjectorScreen] = []
    private(set) var chosenUUID: String?
    var showsTestPattern = false

    var warning: ProjectorWarning? {
        if case .hidden(let warning) = plan { warning } else { nil }
    }

    var shownScreen: ProjectorScreen? {
        if case .show(let screen, _) = plan { screen } else { nil }
    }

    @ObservationIgnored private let environment: any ProjectorDisplayEnvironment
    @ObservationIgnored private let store: ProjectorDisplayStore
    @ObservationIgnored private let sleep: any SleepBlocker
    @ObservationIgnored private let driver: any ProjectorWindowDriving
    @ObservationIgnored private let settle: any SettleScheduling
    @ObservationIgnored private var cancelSettle: (() -> Void)?

    init(
        environment: any ProjectorDisplayEnvironment, store: ProjectorDisplayStore,
        sleep: any SleepBlocker, driver: any ProjectorWindowDriving,
        settle: any SettleScheduling = DispatchSettleScheduler()
    ) {
        self.environment = environment
        self.store = store
        self.sleep = sleep
        self.driver = driver
        self.settle = settle
        screens = environment.screens()
        chosenUUID = store.remembered
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        sleep.begin()
        refresh()
    }

    func close() {
        guard isOpen else { return }
        release()
        driver.close()
    }

    func appWillTerminate() {
        close()
    }

    func windowClosedByUser() {
        guard isOpen else { return }
        release()
    }

    func confirmReturnedDisplay(_ uuid: String) {
        refreshScreens()
        guard case .hidden(.displayIdentityChanged(let candidate)) = nextPlan(),
            candidate.uuid == ProjectorScreen.normalized(uuid)
        else { return }
        choose(candidate.uuid)
    }

    func choose(_ uuid: String) {
        let wanted = ProjectorScreen.normalized(uuid)
        refreshScreens()
        guard screens.contains(where: { $0.uuid == wanted }) else { return }
        cancelPendingSettle()
        if let screen = screens.first(where: { $0.uuid == wanted }) { store.remember(screen) }
        chosenUUID = wanted
        if isOpen { refresh() }
    }

    /// Entry for screen-parameter notifications. Losing the display hides the window immediately,
    /// because AppKit may already have moved it onto the operator's screen; anything that shows or
    /// moves it waits until the notifications stop.
    func screenParametersChanged() {
        refreshScreens()
        guard isOpen else { return }
        cancelPendingSettle()
        let next = nextPlan()
        guard next != plan else { return }
        if case .show = next {
            cancelSettle = settle.schedule(after: Self.settleInterval) { [weak self] in
                self?.cancelSettle = nil
                self?.screensChanged()
            }
        } else {
            refresh()
        }
    }

    func screensChanged() {
        refreshScreens()
        if isOpen { refresh() }
    }

    private func cancelPendingSettle() {
        cancelSettle?()
        cancelSettle = nil
    }

    private func nextPlan() -> ProjectorPlan {
        ProjectorPlanner.plan(
            isOpen: isOpen, remembered: store.remembered, rememberedLook: store.rememberedLook, screens: screens,
            isMirroring: environment.isMirroring())
    }

    private func release() {
        cancelPendingSettle()
        isOpen = false
        plan = .closed
        showsTestPattern = false
        sleep.end()
    }

    private func refreshScreens() {
        screens = environment.screens()
        chosenUUID = store.remembered
    }

    private func refresh() {
        refreshScreens()
        let next = nextPlan()
        guard next != plan else { return }
        let wasShown = if case .show = plan { true } else { false }
        plan = next
        switch next {
        case .show(let screen, let frame):
            if store.remembered != screen.uuid || store.rememberedLook != ProjectorDisplayLook(screen) {
                store.remember(screen)
                chosenUUID = screen.uuid
            }
            driver.show(on: screen, frame: frame)
        case .hidden:
            if wasShown { driver.hide() }
        case .closed:
            break
        }
    }
}

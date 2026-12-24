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
    private(set) var isOpen = false
    private(set) var plan = ProjectorPlan.closed
    private(set) var screens: [ProjectorScreen] = []
    private(set) var chosenUUID: String?
    var showsTestPattern = false

    var warning: ProjectorWarning? {
        if case .hidden(let warning) = plan { warning } else { nil }
    }

    @ObservationIgnored private let environment: any ProjectorDisplayEnvironment
    @ObservationIgnored private let store: ProjectorDisplayStore
    @ObservationIgnored private let sleep: any SleepBlocker
    @ObservationIgnored private let driver: any ProjectorWindowDriving

    init(
        environment: any ProjectorDisplayEnvironment, store: ProjectorDisplayStore,
        sleep: any SleepBlocker, driver: any ProjectorWindowDriving
    ) {
        self.environment = environment
        self.store = store
        self.sleep = sleep
        self.driver = driver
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

    func choose(_ uuid: String) {
        let wanted = ProjectorScreen.normalized(uuid)
        refreshScreens()
        guard screens.contains(where: { $0.uuid == wanted }) else { return }
        store.remember(wanted)
        chosenUUID = wanted
        if isOpen { refresh() }
    }

    func screensChanged() {
        refreshScreens()
        if isOpen { refresh() }
    }

    private func release() {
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
        let next = ProjectorPlanner.plan(
            isOpen: isOpen, remembered: store.remembered, screens: screens,
            isMirroring: environment.isMirroring())
        guard next != plan else { return }
        let wasShown = if case .show = plan { true } else { false }
        plan = next
        switch next {
        case .show(let screen, let frame):
            if store.remembered == nil {
                store.remember(screen.uuid)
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

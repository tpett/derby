import AppKit
import XCTest

@testable import DerbyApp

@MainActor
final class AppLifecycleObserverTests: XCTestCase {
    private func rig() -> (NotificationCenter, () -> [String], AppLifecycleObserver) {
        let center = NotificationCenter()
        var events: [String] = []
        let observer = AppLifecycleObserver(
            center: center, onResign: { events.append("resign") }, onActivate: { events.append("activate") },
            onTerminate: { events.append("terminate") })
        return (center, { events }, observer)
    }

    func testEachAppNotificationReachesItsCallback() {
        let (center, events, observer) = rig()
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertEqual(events(), ["resign", "activate", "terminate"])
        withExtendedLifetime(observer) {}
    }

    func testReleasingTheObserverStopsTheCallbacks() {
        let center = NotificationCenter()
        var count = 0
        var observer: AppLifecycleObserver? = AppLifecycleObserver(
            center: center, onResign: { count += 1 }, onActivate: {}, onTerminate: {})
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        observer = nil
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        XCTAssertEqual(count, 1)
        XCTAssertNil(observer)
    }
}

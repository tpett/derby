import CoreGraphics
import XCTest

@testable import DerbyApp

private final class FakeEnvironment: ProjectorDisplayEnvironment {
    var current: [ProjectorScreen]
    var mirroring = false
    init(_ screens: [ProjectorScreen]) { current = screens }
    func screens() -> [ProjectorScreen] { current }
    func isMirroring() -> Bool { mirroring }
}

private final class FakeDriver: ProjectorWindowDriving {
    enum Call: Equatable { case show(String, CGRect), hide, close }
    var calls: [Call] = []
    func show(on screen: ProjectorScreen, frame: CGRect) { calls.append(.show(screen.uuid, frame)) }
    func hide() { calls.append(.hide) }
    func close() { calls.append(.close) }
}

private final class FakeSleep: SleepBlocker {
    var begun = 0
    var ended = 0
    func begin() { begun += 1 }
    func end() { ended += 1 }
}

private final class MemoryStorage: ProjectorStorage {
    var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String?, forKey key: String) { values[key] = value }
}

@MainActor
final class ProjectorHostTests: XCTestCase {
    private let laptop = ProjectorScreen(
        uuid: "AAA", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
    private let projector = ProjectorScreen(
        uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMain: false)
    private let spare = ProjectorScreen(
        uuid: "CCC", name: "Spare", frame: CGRect(x: 3432, y: 0, width: 1280, height: 720), isMain: false)

    private struct Rig {
        var host: ProjectorHost
        var environment: FakeEnvironment
        var driver: FakeDriver
        var sleep: FakeSleep
        var storage: MemoryStorage
    }

    private func rig(_ screens: [ProjectorScreen], remembered: String? = nil) -> Rig {
        let storage = MemoryStorage()
        if let remembered { storage.values[ProjectorDisplayStore.key] = remembered }
        let environment = FakeEnvironment(screens)
        let driver = FakeDriver()
        let sleep = FakeSleep()
        let host = ProjectorHost(
            environment: environment, store: ProjectorDisplayStore(storage: storage), sleep: sleep,
            driver: driver)
        return Rig(host: host, environment: environment, driver: driver, sleep: sleep, storage: storage)
    }

    func testOpeningUsesAndRemembersTheFirstExternalDisplay() {
        let r = rig([laptop, projector])
        r.host.open()
        XCTAssertTrue(r.host.isOpen)
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame)])
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
        XCTAssertNil(r.host.warning)
    }

    func testOpeningOnTheRememberedDisplayDoesNotRewriteTheChoice() {
        let r = rig([laptop, projector, spare], remembered: "CCC")
        r.host.open()
        XCTAssertEqual(r.driver.calls, [.show("CCC", spare.frame)])
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "CCC")
    }

    func testLosingTheDisplayHidesTheWindowWarnsAndKeepsTheSleepHold() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.current = [laptop]
        r.host.screensChanged()
        XCTAssertEqual(r.driver.calls.last, .hide)
        XCTAssertEqual(r.host.warning, .displayLost)
        XCTAssertTrue(r.host.isOpen)
        XCTAssertEqual(r.sleep.ended, 0)
    }

    func testTheWindowReturnsWhenTheDisplayDoes() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.current = [laptop]
        r.host.screensChanged()
        r.environment.current = [laptop, projector]
        r.host.screensChanged()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide, .show("BBB", projector.frame)])
        XCTAssertNil(r.host.warning)
    }

    func testAScreenChangeThatLeavesThePlanAloneDoesNotTouchTheWindow() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.current = [laptop, projector, spare]
        r.host.screensChanged()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame)])
    }

    func testAResolutionChangeMovesTheWindowToTheNewFrame() {
        let r = rig([laptop, projector])
        r.host.open()
        let resized = ProjectorScreen(
            uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 1280, height: 720), isMain: false)
        r.environment.current = [laptop, resized]
        r.host.screensChanged()
        XCTAssertEqual(r.driver.calls.last, .show("BBB", resized.frame))
    }

    func testMirroringWarnsAndHidesTheWindow() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.mirroring = true
        r.host.screensChanged()
        XCTAssertEqual(r.host.warning, .mirrored)
        XCTAssertEqual(r.driver.calls.last, .hide)
    }

    func testOpeningWithNoExternalDisplayStaysHiddenAndWarns() {
        let r = rig([laptop])
        r.host.open()
        XCTAssertEqual(r.host.warning, .noDisplay)
        XCTAssertEqual(r.driver.calls, [])
        XCTAssertNil(r.storage.values[ProjectorDisplayStore.key])
    }

    func testChoosingADisplayRemembersItAndMovesTheWindow() {
        let r = rig([laptop, projector, spare])
        r.host.open()
        r.host.choose("ccc")
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "CCC")
        XCTAssertEqual(r.driver.calls.last, .show("CCC", spare.frame))
    }

    func testChoosingADisplayThatIsNotConnectedChangesNothing() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.choose("ZZZ")
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
    }

    func testSleepIsHeldOnceWhileOpenAndReleasedOnClose() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.open()
        XCTAssertEqual(r.sleep.begun, 1)
        r.host.close()
        XCTAssertEqual(r.sleep.ended, 1)
        XCTAssertEqual(r.driver.calls.last, .close)
        XCTAssertFalse(r.host.isOpen)
        XCTAssertNil(r.host.warning)
    }

    func testClosingTheWindowByHandReleasesEverythingWithoutClosingTwice() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.windowClosedByUser()
        XCTAssertFalse(r.host.isOpen)
        XCTAssertEqual(r.sleep.ended, 1)
        XCTAssertFalse(r.driver.calls.contains(.close))
    }

    func testReopeningAfterCloseShowsTheWindowAgain() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.close()
        r.host.open()
        XCTAssertEqual(r.driver.calls.suffix(1), [.show("BBB", projector.frame)])
        XCTAssertEqual(r.sleep.begun, 2)
    }

    func testTheMenuListsEveryConnectedDisplayAndMarksTheChosenOne() {
        let r = rig([laptop, projector, spare], remembered: "CCC")
        r.host.screensChanged()
        XCTAssertEqual(r.host.screens.map(\.uuid), ["AAA", "BBB", "CCC"])
        XCTAssertEqual(r.host.chosenUUID, "CCC")
    }
}

final class ProjectorDisplayStoreTests: XCTestCase {
    func testRoundTripsAnUppercasedUUID() {
        let storage = MemoryStorage()
        let store = ProjectorDisplayStore(storage: storage)
        XCTAssertNil(store.remembered)
        store.remember(" ab-12 ")
        XCTAssertEqual(store.remembered, "AB-12")
        XCTAssertEqual(storage.values["projectorDisplayUUID"], "AB-12")
        store.forget()
        XCTAssertNil(store.remembered)
    }

    func testABlankStoredValueReadsAsNothingRemembered() {
        let storage = MemoryStorage()
        storage.values["projectorDisplayUUID"] = "  "
        XCTAssertNil(ProjectorDisplayStore(storage: storage).remembered)
    }
}

final class SleepBlockerTests: XCTestCase {
    private final class Token: NSObject {}

    private final class Process: ActivityProviding {
        var begun: [(ProcessInfo.ActivityOptions, String)] = []
        var ended = 0
        func beginActivity(options: ProcessInfo.ActivityOptions, reason: String) -> any NSObjectProtocol {
            begun.append((options, reason))
            return Token()
        }
        func endActivity(_ activity: any NSObjectProtocol) { ended += 1 }
    }

    func testBlocksDisplayAndSystemIdleSleepOnceUntilEnded() {
        let process = Process()
        let blocker = ActivitySleepBlocker(process: process)
        blocker.begin()
        blocker.begin()
        XCTAssertEqual(process.begun.count, 1)
        XCTAssertTrue(process.begun[0].0.contains(.idleDisplaySleepDisabled))
        XCTAssertTrue(process.begun[0].0.contains(.idleSystemSleepDisabled))
        blocker.end()
        blocker.end()
        XCTAssertEqual(process.ended, 1)
        blocker.begin()
        XCTAssertEqual(process.begun.count, 2)
    }
}

final class PointerHiderTests: XCTestCase {
    private func hider() -> (PointerHider, () -> (hides: Int, shows: Int)) {
        var hides = 0
        var shows = 0
        return (PointerHider(hide: { hides += 1 }, show: { shows += 1 }), { (hides, shows) })
    }

    func testEnteringHidesOnceAndLeavingShowsOnce() {
        let (hider, counts) = hider()
        hider.setInside(true)
        hider.setInside(true)
        XCTAssertEqual(counts().hides, 1)
        hider.setInside(false)
        hider.setInside(false)
        XCTAssertEqual(counts().shows, 1)
    }

    func testReleasingWhileHiddenRestoresThePointerAndLaterReleasesDoNothing() {
        let (hider, counts) = hider()
        hider.setInside(true)
        hider.release()
        hider.release()
        XCTAssertEqual(counts().shows, 1)
        hider.setInside(false)
        XCTAssertEqual(counts().shows, 1)
    }

    func testNeverShowsAPointerItDidNotHide() {
        let (hider, counts) = hider()
        hider.release()
        hider.setInside(false)
        XCTAssertEqual(counts().shows, 0)
    }
}

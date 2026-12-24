import CoreGraphics
import XCTest

@testable import DerbyApp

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
        var storage: MemoryProjectorStorage
        var settle: FakeSettleScheduler
    }

    private func rig(_ screens: [ProjectorScreen], remembered: String? = nil) -> Rig {
        let storage = MemoryProjectorStorage()
        if let remembered { storage.values[ProjectorDisplayStore.key] = remembered }
        let environment = FakeEnvironment(screens)
        let driver = FakeDriver()
        let sleep = FakeSleep()
        let settle = FakeSettleScheduler()
        let host = ProjectorHost(
            environment: environment, store: ProjectorDisplayStore(storage: storage), sleep: sleep,
            driver: driver, settle: settle)
        return Rig(host: host, environment: environment, driver: driver, sleep: sleep, storage: storage, settle: settle)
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

    func testQuittingClosesTheWindowAndEndsTheSleepHold() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.appWillTerminate()
        XCTAssertEqual(r.driver.calls.last, .close)
        XCTAssertEqual(r.sleep.ended, 1)
        r.host.appWillTerminate()
        XCTAssertEqual(r.sleep.ended, 1)
    }

    func testReopeningAfterCloseShowsTheWindowAgain() {
        let r = rig([laptop, projector])
        r.host.open()
        r.host.close()
        r.host.open()
        XCTAssertEqual(r.driver.calls.suffix(1), [.show("BBB", projector.frame)])
        XCTAssertEqual(r.sleep.begun, 2)
    }

    func testALostDisplayHidesTheWindowAtOnceWithoutWaitingForTheScreenChangesToSettle() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.current = [laptop]
        r.host.screenParametersChanged()
        XCTAssertEqual(r.driver.calls.last, .hide)
        XCTAssertEqual(r.host.warning, .displayLost)
    }

    func testAReturningDisplayWaitsForTheBurstToSettleThenShowsOnce() {
        let r = rig([laptop, projector])
        r.host.open()
        r.environment.current = [laptop]
        r.host.screenParametersChanged()
        r.environment.current = [laptop, projector]
        r.host.screenParametersChanged()
        r.host.screenParametersChanged()
        r.host.screenParametersChanged()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide])
        XCTAssertEqual(r.settle.live.count, 1)
        XCTAssertEqual(r.settle.live.first?.delay, ProjectorHost.settleInterval)
        r.settle.fire()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide, .show("BBB", projector.frame)])
        XCTAssertNil(r.host.warning)
    }

    func testAResolutionChangeIsAppliedOnlyAfterTheScreenSettles() {
        let r = rig([laptop, projector])
        r.host.open()
        let resized = ProjectorScreen(
            uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 3840, height: 2160), isMain: false,
            scale: 1)
        r.environment.current = [laptop, resized]
        r.host.screenParametersChanged()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame)])
        r.settle.fire()
        XCTAssertEqual(r.driver.calls.last, .show("BBB", resized.frame))
    }

    func testClosingCancelsAPendingSettle() {
        let r = rig([laptop, projector])
        r.host.open()
        let resized = ProjectorScreen(
            uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 3840, height: 2160), isMain: false)
        r.environment.current = [laptop, resized]
        r.host.screenParametersChanged()
        XCTAssertEqual(r.settle.live.count, 1)
        r.host.close()
        XCTAssertTrue(r.settle.live.isEmpty)
        XCTAssertTrue(r.settle.scheduled.allSatisfy(\.cancelled))
        r.settle.fire()
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .close])
    }

    private func identityChangedRig() -> (Rig, ProjectorScreen) {
        let r = rig([laptop, projector])
        r.host.open()
        let returned = ProjectorScreen(uuid: "NEW", name: "Projector", frame: projector.frame, isMain: false)
        r.environment.current = [laptop, returned]
        r.host.screensChanged()
        return (r, returned)
    }

    func testConfirmingAReturnedDisplayShowsItWhenItIsStillTheUniqueLookalike() {
        let (r, returned) = identityChangedRig()
        r.host.confirmReturnedDisplay("new")
        XCTAssertEqual(r.driver.calls.last, .show("NEW", returned.frame))
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "NEW")
    }

    func testAStaleConfirmationAfterTheCandidateBecameTheMainScreenDoesNothing() {
        let (r, returned) = identityChangedRig()
        let main = ProjectorScreen(uuid: "NEW", name: "Projector", frame: returned.frame, isMain: true)
        r.environment.current = [main, laptop]
        r.host.confirmReturnedDisplay("NEW")
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide])
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
    }

    func testAStaleConfirmationAfterASizeChangeDoesNothing() {
        let (r, _) = identityChangedRig()
        let resized = ProjectorScreen(
            uuid: "NEW", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 1280, height: 720), isMain: false)
        r.environment.current = [laptop, resized]
        r.host.confirmReturnedDisplay("NEW")
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide])
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
    }

    func testAStaleConfirmationWhenASecondLookalikeAppearedDoesNothing() {
        let (r, returned) = identityChangedRig()
        let twin = ProjectorScreen(uuid: "TWIN", name: "Projector", frame: returned.frame, isMain: false)
        r.environment.current = [laptop, returned, twin]
        r.host.confirmReturnedDisplay("NEW")
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide])
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
    }

    func testConfirmingAScreenThatIsNotTheOfferedOneDoesNothing() {
        let (r, _) = identityChangedRig()
        r.host.confirmReturnedDisplay("AAA")
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "BBB")
    }

    func testAReconnectUnderANewUUIDWaitsForTheOperatorInsteadOfUsingAnyScreen() {
        let r = rig([laptop, projector])
        r.host.open()
        let returned = ProjectorScreen(
            uuid: "NEW", name: "Projector", frame: projector.frame, isMain: false)
        r.environment.current = [laptop]
        r.host.screenParametersChanged()
        r.environment.current = [laptop, returned]
        r.host.screenParametersChanged()
        r.settle.fire()
        XCTAssertEqual(r.host.warning, .displayIdentityChanged(returned))
        XCTAssertEqual(r.driver.calls, [.show("BBB", projector.frame), .hide])
        r.host.choose("NEW")
        XCTAssertEqual(r.driver.calls.last, .show("NEW", returned.frame))
        XCTAssertEqual(r.storage.values[ProjectorDisplayStore.key], "NEW")
        XCTAssertNil(r.host.warning)
    }

    func testTheRememberedLookFollowsAResolutionChange() {
        let r = rig([laptop, projector])
        r.host.open()
        let resized = ProjectorScreen(
            uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 1280, height: 720), isMain: false)
        r.environment.current = [laptop, resized]
        r.host.screensChanged()
        XCTAssertEqual(
            ProjectorDisplayStore(storage: r.storage).rememberedLook,
            ProjectorDisplayLook(name: "Projector", size: CGSize(width: 1280, height: 720)))
    }

    func testTheShownScreenIsTheOneTheWindowIsOn() {
        let r = rig([laptop, projector])
        XCTAssertNil(r.host.shownScreen)
        r.host.open()
        XCTAssertEqual(r.host.shownScreen, projector)
        r.environment.current = [laptop]
        r.host.screensChanged()
        XCTAssertNil(r.host.shownScreen)
    }

    func testTheMenuListsEveryConnectedDisplayAndMarksTheChosenOne() {
        let r = rig([laptop, projector, spare], remembered: "CCC")
        r.host.screensChanged()
        XCTAssertEqual(r.host.screens.map(\.uuid), ["AAA", "BBB", "CCC"])
        XCTAssertEqual(r.host.chosenUUID, "CCC")
    }
}

final class ProjectorDisplayStoreTests: XCTestCase {
    private let airplay = ProjectorScreen(
        uuid: " ab-12 ", name: "AirPlay TV", frame: CGRect(x: 0, y: 0, width: 1920.4, height: 1080), isMain: false)

    func testRoundTripsAnUppercasedUUIDAndTheDisplayLook() {
        let storage = MemoryProjectorStorage()
        let store = ProjectorDisplayStore(storage: storage)
        XCTAssertNil(store.remembered)
        XCTAssertNil(store.rememberedLook)
        store.remember(airplay)
        XCTAssertEqual(store.remembered, "AB-12")
        XCTAssertEqual(storage.values["projectorDisplayUUID"], "AB-12")
        XCTAssertEqual(
            store.rememberedLook, ProjectorDisplayLook(name: "AirPlay TV", size: CGSize(width: 1921, height: 1080)))
        store.forget()
        XCTAssertNil(store.remembered)
        XCTAssertNil(store.rememberedLook)
    }

    func testAUUIDRememberedBeforeLooksWereStoredHasNoLook() {
        let storage = MemoryProjectorStorage()
        storage.values["projectorDisplayUUID"] = "AB-12"
        XCTAssertNil(ProjectorDisplayStore(storage: storage).rememberedLook)
    }

    func testABlankStoredValueReadsAsNothingRemembered() {
        let storage = MemoryProjectorStorage()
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

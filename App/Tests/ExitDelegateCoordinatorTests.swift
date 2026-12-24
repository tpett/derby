import AppKit
import XCTest

@testable import DerbyApp

@MainActor
final class ExitDelegateCoordinatorTests: XCTestCase {
    private var slot: FakeAppSlot!
    private var appDelegate: StubAppDelegate!
    private var windowDelegate: StubWindowDelegate!
    private var window: NSWindow!
    private var replies: [Bool] = []
    private var closed: [NSWindow] = []
    private var coordinator: ExitDelegateCoordinator!

    override func setUp() async throws {
        slot = FakeAppSlot()
        appDelegate = StubAppDelegate()
        slot.delegate = appDelegate
        windowDelegate = StubWindowDelegate()
        window = makeWindow(delegate: windowDelegate)
        replies = []
        closed = []
        coordinator = ExitDelegateCoordinator(
            appSlot: slot, replyToTermination: { self.replies.append($0) },
            closeWindow: { self.closed.append($0) })
    }

    private func makeWindow(delegate: (any NSWindowDelegate)? = nil) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.delegate = delegate
        return window
    }

    private func shouldClose(_ window: NSWindow) -> Bool {
        window.delegate?.windowShouldClose?(window) ?? true
    }

    private func shouldTerminate() -> NSApplication.TerminateReply {
        slot.delegate?.applicationShouldTerminate?(NSApp) ?? .terminateNow
    }

    func testCleanRegistrationsLeaveTheOriginalWindowAndQuitPolicyInForce() {
        let clean = FakeExitModel(dirty: false)
        _ = coordinator.register(clean, in: window)
        XCTAssertTrue(shouldClose(window))
        windowDelegate.allowsClose = false
        XCTAssertFalse(shouldClose(window))
        XCTAssertEqual(shouldTerminate(), .terminateNow)
        appDelegate.reply = .terminateCancel
        XCTAssertEqual(shouldTerminate(), .terminateCancel)
        XCTAssertEqual(closed, [])
    }

    func testClosingWithEditsWaitsForTheDecisionThenClosesTheWindow() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        XCTAssertFalse(shouldClose(window))
        XCTAssertEqual(model.requests, 1)
        XCTAssertEqual(closed, [])
        model.answer(true)
        XCTAssertEqual(closed, [window])
    }

    func testKeepingTheEditsKeepsTheWindowOpen() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        XCTAssertFalse(shouldClose(window))
        model.answer(false)
        XCTAssertEqual(closed, [])
    }

    func testEveryDirtyRegistrationIsAskedInTurnBeforeTheWindowCloses() {
        let first = FakeExitModel()
        let second = FakeExitModel()
        _ = coordinator.register(first, in: window)
        _ = coordinator.register(second, in: window)
        XCTAssertFalse(shouldClose(window))
        XCTAssertEqual([first.requests, second.requests], [1, 0])
        first.answer(true)
        XCTAssertEqual([first.requests, second.requests], [1, 1])
        XCTAssertEqual(closed, [])
        second.answer(true)
        XCTAssertEqual(closed, [window])
    }

    func testARefusalStopsTheLaterQuestionsAndTheClose() {
        let first = FakeExitModel()
        let second = FakeExitModel()
        _ = coordinator.register(first, in: window)
        _ = coordinator.register(second, in: window)
        XCTAssertFalse(shouldClose(window))
        first.answer(false)
        XCTAssertEqual(second.requests, 0)
        XCTAssertEqual(closed, [])
    }

    func testTheOriginalWindowPolicyCanStillVetoAfterEveryDecision() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        windowDelegate.allowsClose = false
        XCTAssertFalse(shouldClose(window))
        model.answer(true)
        XCTAssertEqual(closed, [])
    }

    func testQuittingWithEditsWaitsThenRepliesAfterTheOriginalPolicyAgrees() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        XCTAssertEqual(shouldTerminate(), .terminateLater)
        XCTAssertEqual(appDelegate.asked, 0)
        model.answer(true)
        XCTAssertEqual(appDelegate.asked, 1)
        XCTAssertEqual(replies, [true])
    }

    func testQuittingIsCancelledWhenTheEditsAreKeptOrTheOriginalPolicyCancels() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        XCTAssertEqual(shouldTerminate(), .terminateLater)
        model.answer(false)
        XCTAssertEqual(replies, [false])
        XCTAssertEqual(appDelegate.asked, 0)
        model.isDirty = true
        appDelegate.reply = .terminateCancel
        XCTAssertEqual(shouldTerminate(), .terminateLater)
        model.answer(true)
        XCTAssertEqual(replies, [false, false])
    }

    func testQuittingAsksEveryWindowsRegistrations() {
        let other = makeWindow()
        let mine = FakeExitModel()
        let theirs = FakeExitModel()
        _ = coordinator.register(mine, in: window)
        _ = coordinator.register(theirs, in: other)
        XCTAssertEqual(shouldTerminate(), .terminateLater)
        mine.answer(true)
        XCTAssertEqual(theirs.requests, 1)
        theirs.answer(true)
        XCTAssertEqual(replies, [true])
    }

    func testClosingOneWindowOnlyAsksThatWindowsRegistrations() {
        let other = makeWindow()
        let mine = FakeExitModel()
        let theirs = FakeExitModel()
        _ = coordinator.register(mine, in: window)
        _ = coordinator.register(theirs, in: other)
        XCTAssertFalse(shouldClose(window))
        XCTAssertEqual(theirs.requests, 0)
    }

    func testOtherDelegateMessagesReachTheOriginalDelegates() {
        let model = FakeExitModel()
        _ = coordinator.register(model, in: window)
        window.delegate?.windowDidResize?(Notification(name: NSWindow.didResizeNotification))
        XCTAssertEqual(windowDelegate.resizes, 1)
        XCTAssertEqual(
            slot.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: true), false)
    }

    func testRemovingEveryRegistrationInAnyOrderRestoresTheOriginalDelegates() {
        for order in [[0, 1], [1, 0]] {
            let other = makeWindow(delegate: windowDelegate)
            let models = [FakeExitModel(), FakeExitModel()]
            let tokens = [
                coordinator.register(models[0], in: window),
                coordinator.register(models[1], in: other),
            ]
            defer { withExtendedLifetime(models) {} }
            XCTAssertNotIdentical(slot.delegate, appDelegate)
            coordinator.unregister(tokens[order[0]])
            let remaining: NSWindow = order[1] == 0 ? window : other
            XCTAssertFalse(shouldClose(remaining))
            XCTAssertNotIdentical(slot.delegate, appDelegate)
            coordinator.unregister(tokens[order[1]])
            XCTAssertIdentical(window.delegate, windowDelegate)
            XCTAssertIdentical(other.delegate, windowDelegate)
            XCTAssertIdentical(slot.delegate, appDelegate)
            XCTAssertEqual(coordinator.registrationCount, 0)
        }
    }

    func testRemovingTheFirstOfTwoRegistrationsOnAWindowKeepsTheSecondGuarding() {
        let departing = FakeExitModel()
        let first = coordinator.register(departing, in: window)
        let second = FakeExitModel()
        _ = coordinator.register(second, in: window)
        coordinator.unregister(first)
        XCTAssertFalse(shouldClose(window))
        XCTAssertEqual(second.requests, 1)
    }

    func testAnUnregisteredModelIsNeverAsked() {
        let model = FakeExitModel()
        let token = coordinator.register(model, in: window)
        coordinator.unregister(token)
        XCTAssertTrue(shouldClose(window))
        XCTAssertEqual(model.requests, 0)
    }

    func testAnAbandonedModelIsNotKeptAliveByItsRegistration() {
        weak var weakModel: FakeExitModel?
        autoreleasepool {
            let model = FakeExitModel()
            weakModel = model
            _ = coordinator.register(model, in: window)
        }
        XCTAssertNil(weakModel)
        XCTAssertTrue(shouldClose(window))
        XCTAssertEqual(shouldTerminate(), .terminateNow)
    }

    func testAModelWithADecisionInFlightIsNotKeptAliveByTheCoordinator() {
        weak var weakModel: FakeExitModel?
        autoreleasepool {
            let model = FakeExitModel()
            weakModel = model
            _ = coordinator.register(model, in: window)
            _ = shouldClose(window)
        }
        XCTAssertNil(weakModel)
        XCTAssertEqual(closed, [])
    }
}

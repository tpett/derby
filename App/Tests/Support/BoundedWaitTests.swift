import Observation
import XCTest

@testable import DerbyApp

@Observable @MainActor
private final class Counter {
    var value = 0
}

@MainActor
final class BoundedWaitTests: XCTestCase {
    private let brief: Duration = .milliseconds(50)

    func testWaitingOnObservedStateEndsWhenItChanges() async {
        let counter = Counter()
        let bump = Task { counter.value = 3 }
        let met = await BoundedWait.until(timeout: .seconds(5)) { counter.value == 3 }
        await bump.value
        XCTAssertTrue(met)
    }

    func testWaitingOnStateThatNeverChangesTimesOutInsteadOfHanging() async {
        let counter = Counter()
        let met = await BoundedWait.until(timeout: brief) { counter.value == 1 }
        XCTAssertFalse(met)
    }

    func testWaitingOnUnobservedStateFindsItWhenItChanges() async {
        var flag = false
        let flip = Task { flag = true }
        let met = await BoundedWait.polling(timeout: .seconds(5)) { flag }
        await flip.value
        XCTAssertTrue(met)
    }

    func testPollingATestThatNeverHoldsTimesOut() async {
        let met = await BoundedWait.polling(timeout: brief) { false }
        XCTAssertFalse(met)
    }

    func testARequiredWaitThatTimesOutNamesWhatItWaitedFor() async {
        do {
            try await BoundedWait.require("the heat to be staged", timeout: brief) { false }
            XCTFail("expected a timeout")
        } catch let timeout as WaitTimeout {
            XCTAssertTrue(timeout.description.contains("the heat to be staged"), timeout.description)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testALatchThatIsNeverEnteredTimesOutAndLaterEntriesPassThrough() async {
        let latch = Latch()
        let entered = await latch.enteredWithin(brief)
        XCTAssertFalse(entered)
        await latch.enter()
    }

    func testALatchReportsEntryAndHoldsTheWorkerUntilReleased() async {
        let latch = Latch()
        let finished = Counter()
        let worker = Task {
            await latch.enter()
            finished.value = 1
        }
        let entered = await latch.enteredWithin(.seconds(5))
        XCTAssertTrue(entered)
        XCTAssertEqual(finished.value, 0)
        await latch.release()
        await worker.value
        XCTAssertEqual(finished.value, 1)
    }

    func testAGateThatNobodyWaitsAtTimesOutAndOpensForCleanup() async {
        let gate = CameraGate()
        let waiting = await gate.waitingWithin(brief)
        XCTAssertFalse(waiting)
        await gate.wait()
    }

    func testAGateReportsAWaiterBeforeItIsOpened() async {
        let gate = CameraGate()
        let passed = Counter()
        let worker = Task {
            await gate.wait()
            passed.value = 1
        }
        let waiting = await gate.waitingWithin(.seconds(5))
        XCTAssertTrue(waiting)
        XCTAssertEqual(passed.value, 0)
        gate.open()
        await worker.value
        XCTAssertEqual(passed.value, 1)
    }
}

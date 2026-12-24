import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

final class TimerMessagesTests: XCTestCase {
    func testEveryHeatWarningHasItsOwnSentence() {
        let warnings: [HeatWarning] = [
            .unknownHeat(1), .illegalTransition(from: .done), .anotherHeatInProgress(2),
            .noPendingResult, .resultDiscardedBeforeArmed, .resultIgnoredNotArmed,
            .gateIgnoredNotArmed, .duplicateResultKeptFirst,
        ]
        let texts = warnings.map { TimerMessages.text(for: .heat($0)) }
        XCTAssertEqual(Set(texts).count, warnings.count)
        XCTAssertTrue(texts.allSatisfy { $0.hasSuffix(".") })
    }

    func testTheOtherWarningsNameTheirLaneAndSensor() {
        XCTAssertEqual(
            TimerMessages.text(for: .timeInEmptyLane(lane: 3, timeUs: 3_012_000)),
            "The timer reported 3.012 for lane 3, which has no car. It was not saved.")
        XCTAssertEqual(
            TimerMessages.text(for: .unmappedSensor(7)), "The timer reported sensor 7, which no lane uses.")
        XCTAssertFalse(TimerMessages.text(for: .storeFailure("disk full")).contains("disk full"))
        XCTAssertEqual(
            TimerMessages.text(for: .invalidTimerSettings),
            "The timer settings are not valid. The defaults apply until they are edited.")
    }

    func testSwitchErrorsExplainThemselves() {
        XCTAssertEqual(TimerMessages.text(for: TimerSwitchError.blocked("Heat 1 is Armed.")), "Heat 1 is Armed.")
        XCTAssertEqual(
            TimerMessages.text(for: TimerSwitchError.busy), "A timer change is already in progress.")
        XCTAssertEqual(
            TimerMessages.text(for: TimerSwitchError.noTimerChosen), "Choose a timer first.")
        XCTAssertEqual(
            TimerMessages.text(for: TimerSwitchError.engine(.timerCommandFailed("x"))),
            "The timer did not respond.")
        XCTAssertEqual(
            TimerMessages.text(for: EngineError.testRunBlocked(heat: 1)),
            "Finish or abort the current heat before a test run.")
    }

    func testSimulatorErrorsExplainThemselves() {
        XCTAssertEqual(
            TimerMessages.text(for: SimulatorError.notArmed), "Start a test run before simulating a run.")
        XCTAssertEqual(TimerMessages.text(for: SimulatorError.notConnected), "The simulator is not connected.")
        XCTAssertEqual(
            TimerMessages.text(for: TimerSwitchError.noSimulator), "The simulator is not the active timer.")
    }

    func testAnUnknownErrorGetsAGenericSentence() {
        struct Other: Error {}
        XCTAssertEqual(TimerMessages.text(for: Other()), "The timer could not be changed.")
    }
}

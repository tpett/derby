import DerbyCore
import XCTest

@testable import DerbyApp

final class RaceControlBannerTests: XCTestCase {
    private func banner(
        heat: HeatStatus? = nil, name: String? = "Heat 3", next: String? = "Heat 4",
        built: Bool = true, pending: Bool = false, complete: Bool = false,
        timer: RaceControlBanner.TimerLink = .connected, noResult: Bool = false
    ) -> RaceControlBanner {
        RaceControlBanner.make(
            RaceControlBanner.Input(
                heat: heat, heatName: heat == nil ? nil : name, nextName: next,
                isScheduleBuilt: built, hasPendingResult: pending, isComplete: complete,
                timer: timer, noResultPrompt: noResult))
    }

    func testNothingInPlayAsksForTheNextHeatToBeStaged() {
        let result = banner()
        XCTAssertEqual(result.kind, .stage)
        XCTAssertEqual(result.title, "Stage Heat 4")
    }

    func testNothingLeftToRaceSaysSo() {
        XCTAssertEqual(banner(next: nil).kind, .idle)
        XCTAssertEqual(banner(next: nil).title, "No heat is waiting")
    }

    func testNoScheduleAsksForOneToBeBuilt() {
        XCTAssertEqual(banner(next: nil, built: false).title, "Build the schedule to start racing")
    }

    func testStagedAsksForArmingWithATimerAndForTypedTimesWithout() {
        XCTAssertEqual(banner(heat: .staged).kind, .arm)
        XCTAssertEqual(banner(heat: .staged).title, "Heat 3 is staged")
        XCTAssertEqual(
            banner(heat: .staged, timer: .detached).detail,
            "No timer is connected. Type each lane's time, then accept.")
        XCTAssertEqual(
            banner(heat: .staged).detail, "Arm the gate when the cars are in place, or type the times.")
    }

    func testArmedAndRunningWaitForTheTimer() {
        XCTAssertEqual(banner(heat: .armed).kind, .waiting)
        XCTAssertEqual(banner(heat: .running).kind, .running)
    }

    func testAResultToReviewWinsOverTheWaitingStates() {
        for status in [HeatStatus.staged, .armed, .running] {
            XCTAssertEqual(banner(heat: status, pending: true).kind, .review, "\(status)")
            XCTAssertEqual(banner(heat: status, complete: true).kind, .review, "\(status)")
        }
    }

    func testTheNoResultPromptOffersTheThreeChoices() {
        let result = banner(heat: .running, noResult: true)
        XCTAssertEqual(result.kind, .noResult)
        XCTAssertEqual(result.detail, "Keep waiting, enter the times by hand, or re-run the heat.")
    }

    func testTheNoResultPromptGivesWayOnceAResultIsSaved() {
        XCTAssertEqual(banner(heat: .running, pending: true, noResult: true).kind, .review)
    }

    func testADisconnectedTimerKeepsTheWorkflowStateAndNeverTellsTheOperatorToArm() {
        let staged = banner(heat: .staged, timer: .disconnected)
        XCTAssertEqual(staged.kind, .arm)
        XCTAssertFalse(staged.detail?.contains("Arm") ?? true, staged.detail ?? "")
        XCTAssertEqual(
            staged.detail, "The timer is disconnected. Type each lane's time, then accept.")
        XCTAssertEqual(banner(heat: .armed, timer: .disconnected).kind, .waiting)
        XCTAssertEqual(banner(heat: .running, timer: .disconnected).kind, .running)
        XCTAssertEqual(
            banner(heat: .running, timer: .disconnected).detail,
            "The timer is disconnected. Type the times or re-run the heat.")
        XCTAssertEqual(banner(heat: .running, pending: true, timer: .disconnected).kind, .review)
        XCTAssertEqual(banner(timer: .disconnected).kind, .stage)
    }
}

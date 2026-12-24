import DerbyCore
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlTimerIndicatorTests: XCTestCase {
    func testTheThreeConnectionStatesReadPlainly() {
        XCTAssertEqual(TimerIndicator.make(.detached).text, "No timer connected.")
        XCTAssertEqual(TimerIndicator.make(.connected(model: nil)).text, "Timer connected.")
        XCTAssertEqual(
            TimerIndicator.make(.connected(model: "FastTrack")).text, "Timer connected: FastTrack.")
        XCTAssertEqual(
            TimerIndicator.make(.disconnected(reason: "cable")).text,
            "Timer disconnected (cable). Retrying every 2 seconds.")
        XCTAssertEqual(
            TimerIndicator.make(.disconnected(reason: nil)).text,
            "Timer disconnected. Retrying every 2 seconds.")
    }

    func testOnlyADisconnectIsFlaggedAsAProblem() {
        XCTAssertFalse(TimerIndicator.make(.detached).isProblem)
        XCTAssertFalse(TimerIndicator.make(.connected(model: nil)).isProblem)
        XCTAssertTrue(TimerIndicator.make(.disconnected(reason: nil)).isProblem)
    }

    func testTheModelShowsTheIndicatorWithNoHeatStagedAndWithOne() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            XCTAssertFalse(m.timerIndicator.isProblem)
            await stub.emit(.disconnected(reason: "cable"))
            await waitUntil { m.timerIndicator.isProblem }
            XCTAssertNil(m.current)
            await m.stageNext()
            XCTAssertTrue(m.timerIndicator.isProblem)
            XCTAssertEqual(m.banner.kind, .arm)
        }
    }

    func testStagedWithADisconnectedTimerDisablesArmAndTheBannerDoesNotAskForIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            await stub.emit(.disconnected(reason: nil))
            await waitUntil { m.timerIndicator.isProblem }
            XCTAssertNotNil(m.armBlocker)
            XCTAssertFalse(m.banner.detail?.contains("Arm") ?? true)
        }
    }
}

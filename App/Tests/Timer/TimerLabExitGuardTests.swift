import AppKit
import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerLabExitGuardTests: XCTestCase {
    private final class Outcomes {
        var termination: [Bool] = []
        var close: [Bool] = []
    }

    private func makeLab(_ f: SettingsFixture) -> TimerLabModel {
        TimerLabModel(
            hub: makeHub(f), store: TimerProfileStore(directory: f.scratch.appendingPathComponent("profiles")))
    }

    private func guardFor(_ lab: TimerLabModel, _ out: Outcomes) -> TimerLabExitGuard {
        TimerLabExitGuard(
            model: lab, finishTermination: { out.termination.append($0) }, finishClose: { out.close.append($0) })
    }

    private func dirtyLab(_ f: SettingsFixture) -> TimerLabModel {
        let lab = makeLab(f)
        lab.duplicate()
        lab.draft.serial.baudRate = 19200
        return lab
    }

    func testACleanLabLetsTheAppQuitAndTheWindowCloseAtOnce() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            let exit = guardFor(lab, Outcomes())
            XCTAssertEqual(exit.shouldTerminate(), .terminateNow)
            XCTAssertTrue(exit.shouldClose())
            XCTAssertNil(lab.pendingChange)
        }
    }

    func testQuittingWithEditsWaitsAndSavingLetsItProceed() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyLab(f)
            let out = Outcomes()
            XCTAssertEqual(guardFor(lab, out).shouldTerminate(), .terminateLater)
            XCTAssertEqual(lab.pendingChange, .exit)
            XCTAssertEqual(out.termination, [])
            lab.saveAndContinue()
            XCTAssertEqual(out.termination, [true])
            XCTAssertEqual(lab.custom.first?.serial.baudRate, 19200)
        }
    }

    func testCancellingTheDecisionKeepsTheAppRunning() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyLab(f)
            let out = Outcomes()
            _ = guardFor(lab, out).shouldTerminate()
            lab.cancelPendingChange()
            XCTAssertEqual(out.termination, [false])
            XCTAssertTrue(lab.isDirty)
        }
    }

    func testDiscardingAnInvalidDraftLetsTheWindowClose() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            lab.draft.serial.dataBits = 9
            let out = Outcomes()
            XCTAssertFalse(guardFor(lab, out).shouldClose())
            XCTAssertFalse(lab.canSaveBeforeLeaving)
            lab.saveAndContinue()
            XCTAssertEqual(out.close, [])
            lab.discardAndContinue()
            XCTAssertEqual(out.close, [true])
        }
    }

    func testAFailedSaveCancelsTheQuit() async throws {
        try await withSettingsFixture { f in
            let lab = dirtyLab(f)
            let directory = f.scratch.appendingPathComponent("profiles")
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
            let out = Outcomes()
            _ = guardFor(lab, out).shouldTerminate()
            lab.saveAndContinue()
            XCTAssertEqual(out.termination, [false])
            XCTAssertNotNil(lab.error)
            XCTAssertTrue(lab.isDirty)
        }
    }
}

import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class RosterDraftSwitchTests: XCTestCase {
    private func details(_ racer: String) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: LevelID(1), class: .official,
            bodyType: .wood)
    }

    private func roster(_ f: SettingsFixture, _ number: Int) -> Entry? {
        f.engine.snapshot.roster.first { $0.carNumber == number }
    }

    func testACleanDraftSwitchesAtOnceWithoutAsking() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.edit(first)
            m.edit(second)
            XCTAssertEqual(m.draft.entryID, second)
            m.newRacer()
            XCTAssertNil(m.draft.entryID)
            XCTAssertNil(m.pendingChange)
        }
    }

    func testTypingJustACarNumberAndPressingReturnLoadsTheMatchWithoutAsking() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: 7)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "7"
            m.submitCarNumber()
            XCTAssertEqual(m.draft.entryID, id)
            XCTAssertNil(m.pendingChange)
        }
    }

    func testSelectingAnotherRowKeepsUnsavedEditsAndAsksWhatToDo() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.edit(first)
            m.draft.weight = "4.50"
            m.edit(second)
            XCTAssertEqual(m.pendingChange, .edit(second, focus: nil))
            XCTAssertEqual(m.draft.entryID, first)
            XCTAssertEqual(m.draft.weight, "4.50")
            XCTAssertTrue(m.isDirty)
        }
    }

    func testCancellingKeepsEveryDraftFieldAndThePendingPhotoFile() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "2"
            m.draft.racerName = "Pat"
            m.draft.weight = "4.2"
            m.draft.inspection = .passed
            await m.attachCapture(from: capture)
            let before = m.draft
            let photo = try XCTUnwrap(m.photoURL)
            m.edit(other)
            m.cancelPendingChange()
            XCTAssertNil(m.pendingChange)
            XCTAssertEqual(m.draft, before)
            XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path))
        }
    }

    func testDiscardingSwitchesToTheChosenRacerAndReleasesThePhoto() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            m.draft.racerName = "Pat"
            await m.attachCapture(from: capture)
            let photo = try XCTUnwrap(m.photoURL)
            m.edit(other)
            m.discardAndContinue()
            XCTAssertNil(m.pendingChange)
            XCTAssertEqual(m.draft.entryID, other)
            XCTAssertFalse(FileManager.default.fileExists(atPath: photo.path))
            XCTAssertEqual(f.engine.snapshot.roster.count, 1)
        }
    }

    func testSavingAndSwitchingPersistsTheEditedRacerBeforeLoadingTheNextOne() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.edit(first)
            m.draft.weight = "4.50"
            m.edit(second)
            await m.saveAndContinue()?.value
            XCTAssertNil(m.pendingChange)
            XCTAssertEqual(roster(f, 1)?.weight, Weight(hundredths: 450))
            XCTAssertEqual(m.draft.entryID, second)
            XCTAssertEqual(m.draft.weight, "")
        }
    }

    func testSavingAndSwitchingStaysPutWhenTheSaveIsRefused() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "9"
            m.draft.racerName = "Pat"
            m.edit(other)
            XCTAssertNotNil(m.pendingChange)
            await m.saveAndContinue()?.value
            XCTAssertEqual(m.draft.racerName, "Pat")
            XCTAssertNil(m.draft.entryID)
            XCTAssertNil(m.pendingChange)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testAnInvalidDraftCannotBeSavedBeforeSwitching() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let m = RosterModel(engine: f.engine)
            m.draft.weight = "heavy"
            m.edit(other)
            XCTAssertFalse(m.canSaveBeforeLeaving)
        }
    }

    func testAddRacerWithUnsavedEditsAsksBeforeBlankingTheForm() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.racerName = "Ann B"
            m.newRacer()
            XCTAssertEqual(m.pendingChange, .newRacer)
            XCTAssertEqual(m.draft.racerName, "Ann B")
            m.discardAndContinue()
            XCTAssertNil(m.draft.entryID)
            XCTAssertEqual(m.draft.racerName, "")
            XCTAssertEqual(roster(f, 1)?.racerName, "Ann")
        }
    }

    func testNumberLookupWithUnsavedEditsAsksBeforeLoadingTheMatch() async throws {
        try await withSettingsFixture { f in
            let match = try f.engine.addEntry(details("Bo"), carNumber: 7)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "7"
            m.draft.racerName = "Typed"
            m.submitCarNumber()
            XCTAssertEqual(m.pendingChange, .edit(match, focus: nil))
            XCTAssertEqual(m.draft.racerName, "Typed")
        }
    }

    func testTheWeighActionKeepsItsWeightFocusAfterTheDecision() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.edit(first)
            m.draft.weight = "4"
            m.perform(.weigh, on: second)
            XCTAssertNil(m.focusRequest)
            m.discardAndContinue()
            XCTAssertEqual(m.draft.entryID, second)
            XCTAssertEqual(m.focusRequest, .weight)
        }
    }

    func testLeavingTheScreenWithUnsavedEditsWaitsForTheDecision() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            m.draft.racerName = "Pat"
            var answers: [Bool] = []
            m.requestExit { answers.append($0) }
            XCTAssertEqual(m.pendingChange, .leave)
            XCTAssertEqual(answers, [])
            m.cancelPendingChange()
            XCTAssertEqual(answers, [false])
            m.requestExit { answers.append($0) }
            m.discardAndContinue()
            XCTAssertEqual(answers, [false, true])
        }
    }

    func testLeavingWithACleanDraftProceedsAtOnce() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            var answers: [Bool] = []
            m.requestExit { answers.append($0) }
            XCTAssertEqual(answers, [true])
        }
    }

    func testSavingBeforeLeavingPersistsTheRacerThenLetsTheScreenGo() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "4"
            m.draft.racerName = "Pat"
            var answers: [Bool] = []
            m.requestExit { answers.append($0) }
            await m.saveAndContinue()?.value
            XCTAssertEqual(answers, [true])
            XCTAssertEqual(roster(f, 4)?.racerName, "Pat")
        }
    }

    func testAnotherDecisionWhileLeavingIsPendingAnswersTheLeaveNo() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let m = RosterModel(engine: f.engine)
            m.draft.racerName = "Pat"
            var answers: [Bool] = []
            m.requestExit { answers.append($0) }
            m.edit(other)
            XCTAssertEqual(answers, [false])
            XCTAssertEqual(m.pendingChange, .edit(other, focus: nil))
        }
    }

    func testTheSidebarStaysOnTheScreenWhileItsGuardRefusesAndLeavesOnceTold() {
        let navigation = AppNavigation()
        navigation.selection = .roster
        var asked: [SidebarScreen] = []
        navigation.departureGuard = {
            asked.append($0)
            return false
        }
        navigation.selection = .schedule
        XCTAssertEqual(navigation.selection, .roster)
        XCTAssertEqual(asked, [.schedule])
        navigation.leave(to: .schedule)
        XCTAssertEqual(navigation.selection, .schedule)
        navigation.selection = .judging
        XCTAssertEqual(navigation.selection, .judging)
    }

    private func suspendedPhotoModel(_ f: SettingsFixture, started: RosterGate, release: RosterGate) -> RosterModel {
        RosterModel(
            engine: f.engine,
            setPhoto: { id, url in
                await started.open()
                await release.wait()
                try await f.engine.setPhoto(id, from: url)
            })
    }

    func testSaveClaimsTheDecisionBeforeAnyAwaitSoAnAlertDismissalCannotCancelIt() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "4"
            m.draft.racerName = "Pat"
            m.edit(other)
            let task = m.saveAndContinue()
            XCTAssertNil(m.pendingChange)
            m.cancelPendingChange()
            await task?.value
            XCTAssertEqual(roster(f, 4)?.racerName, "Pat")
            XCTAssertEqual(m.draft.entryID, other)
        }
    }

    func testRepeatedTriggersDuringASuspendedPhotoSaveWriteOnceAndSwitchOnce() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Bo"), carNumber: 9)
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let started = RosterGate()
            let release = RosterGate()
            let m = suspendedPhotoModel(f, started: started, release: release)
            m.draft.carNumber = "4"
            m.draft.racerName = "Pat"
            await m.attachCapture(from: capture)
            m.edit(other)
            let task = m.saveAndContinue()
            await started.wait()
            XCTAssertNil(m.saveAndContinue())
            m.discardAndContinue()
            m.cancelPendingChange()
            m.edit(other)
            m.newRacer()
            XCTAssertNotNil(m.busyReason)
            XCTAssertEqual(m.draft.entryID, f.engine.snapshot.roster.first { $0.carNumber == 4 }?.id)
            await release.open()
            await task?.value
            XCTAssertEqual(f.engine.snapshot.roster.filter { $0.carNumber == 4 }.count, 1)
            XCTAssertEqual(m.draft.entryID, other)
            XCTAssertNil(m.pendingChange)
        }
    }

    func testDismissingTheAlertWhileALeaveSaveIsSuspendedStillAnswersTheLeaveOnce() async throws {
        try await withSettingsFixture { f in
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let started = RosterGate()
            let release = RosterGate()
            let m = suspendedPhotoModel(f, started: started, release: release)
            m.draft.carNumber = "4"
            m.draft.racerName = "Pat"
            await m.attachCapture(from: capture)
            var answers: [Bool] = []
            m.requestExit { answers.append($0) }
            let task = m.saveAndContinue()
            await started.wait()
            m.cancelPendingChange()
            XCTAssertEqual(answers, [])
            await release.open()
            await task?.value
            XCTAssertEqual(answers, [true])
        }
    }

    func testDiscardingALeaveLeavesACleanDraftForTheSessionGate() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            m.draft.racerName = "Pat"
            m.requestExit { _ in }
            m.discardAndContinue()
            XCTAssertFalse(m.isDirty)
        }
    }

    func testAnAbandonedModelWithAPendingDecisionIsReleased() async throws {
        try await withSettingsFixture { f in
            weak var weakModel: RosterModel?
            var answers: [Bool] = []
            autoreleasepool {
                let m = RosterModel(engine: f.engine)
                weakModel = m
                m.draft.racerName = "Pat"
                m.requestExit { answers.append($0) }
            }
            XCTAssertNil(weakModel)
        }
    }
}

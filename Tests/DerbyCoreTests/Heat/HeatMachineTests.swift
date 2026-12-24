import Testing

@testable import DerbyCore

private let timerLanes = [
    LaneResult(lane: 1, timeUs: 3_000_000, outcome: .finished),
    LaneResult(lane: 2, timeUs: 3_100_000, outcome: .finished),
]
private let otherLanes = [LaneResult(lane: 1, timeUs: 2_900_000, outcome: .finished)]
private let typed = PendingResult(source: .manual, lanes: timerLanes)

private func board(_ heats: Heat...) -> HeatBoard { HeatBoard(heats: heats) }

private func heat(
    _ id: Int, _ status: HeatStatus, pending: PendingResult? = nil, accepted: Bool = false
) -> Heat {
    Heat(id: id, sequence: id, status: status, pending: pending, hasAcceptedRuns: accepted)
}

private func run(_ b: HeatBoard, _ input: HeatInput) -> (HeatBoard, [HeatWarning]) {
    HeatMachine.reduce(b, input)
}

private func status(_ b: HeatBoard, _ id: Int = 1) -> HeatStatus? { b.heat(id)?.status }


@Test func queuedToStagedOnStage() {
    let (b, w) = run(board(heat(1, .queued)), .stage(heat: 1))
    #expect(status(b) == .staged)
    #expect(w.isEmpty)
}

@Test func stagedToQueuedOnUnstage() {
    let (b, w) = run(board(heat(1, .staged)), .unstage(heat: 1))
    #expect(status(b) == .queued)
    #expect(w.isEmpty)
}

@Test func stagedToArmedOnArm() {
    let (b, w) = run(board(heat(1, .staged)), .arm(heat: 1))
    #expect(status(b) == .armed)
    #expect(w.isEmpty)
}

@Test func armedToStagedOnDisarm() {
    let (b, w) = run(board(heat(1, .armed)), .disarm(heat: 1))
    #expect(status(b) == .staged)
    #expect(w.isEmpty)
}

@Test func armedToStagedOnAbort() {
    let (b, _) = run(board(heat(1, .armed)), .abort(heat: 1))
    #expect(status(b) == .staged)
}

@Test func armedToRunningWhenGateOpens() {
    let (b, w) = run(board(heat(1, .armed)), .timerGateOpened)
    #expect(status(b) == .running)
    #expect(w.isEmpty)
}

@Test func runningToStagedOnAbort() {
    let (b, _) = run(board(heat(1, .running)), .abort(heat: 1))
    #expect(status(b) == .staged)
}

@Test func runningToDoneOnAccept() {
    let (b, w) = run(board(heat(1, .running, pending: typed)), .acceptPending(heat: 1))
    #expect(status(b) == .done)
    #expect(b.heat(1)?.hasAcceptedRuns == true)
    #expect(b.heat(1)?.pending == nil)
    #expect(w.isEmpty)
}

@Test func armedToDoneOnAcceptTimerResult() {
    let timer = PendingResult(source: .timer, lanes: timerLanes)
    let (b, _) = run(board(heat(1, .armed, pending: timer)), .acceptPending(heat: 1))
    #expect(status(b) == .done)
}

@Test func armedToDoneOnAcceptTypedTimes() {
    let (b, _) = run(board(heat(1, .armed)), .acceptTyped(heat: 1, lanes: timerLanes))
    #expect(status(b) == .done)
    #expect(b.heat(1)?.hasAcceptedRuns == true)
}

@Test func stagedToDoneOnAcceptTypedTimes() {
    let (b, _) = run(board(heat(1, .staged)), .acceptTyped(heat: 1, lanes: timerLanes))
    #expect(status(b) == .done)
}

@Test func runningToDoneOnAcceptTypedTimes() {
    let (b, _) = run(board(heat(1, .running)), .acceptTyped(heat: 1, lanes: timerLanes))
    #expect(status(b) == .done)
}

@Test func doneToVoidedOnVoid() {
    let (b, _) = run(board(heat(1, .done, accepted: true)), .void(heat: 1))
    #expect(status(b) == .voided)
    #expect(b.heat(1)?.hasAcceptedRuns == true)
}

@Test func voidedToDoneOnRestoreWithAcceptedRuns() {
    let (b, _) = run(board(heat(1, .voided, accepted: true)), .restore(heat: 1))
    #expect(status(b) == .done)
}

@Test func voidedToQueuedOnRestoreWithoutAcceptedRuns() {
    let (b, _) = run(board(heat(1, .voided)), .restore(heat: 1))
    #expect(status(b) == .queued)
}

@Test func queuedToVoidedOnSkipOrDelete() {
    let (b, _) = run(board(heat(1, .queued)), .void(heat: 1))
    #expect(status(b) == .voided)
    #expect(b.heat(1)?.hasAcceptedRuns == false)
}


private func expectIllegal(_ from: HeatStatus, _ input: HeatInput, pending: PendingResult? = nil) {
    let start = board(heat(1, from, pending: pending, accepted: from == .done))
    let (b, w) = run(start, input)
    #expect(b == start)
    #expect(w == [.illegalTransition(from: from)])
}

@Test func stageIsIllegalFromEveryStatusButQueued() {
    for s in HeatStatus.allCases where s != .queued {
        expectIllegal(s, .stage(heat: 1))
    }
}

@Test func unstageIsIllegalFromEveryStatusButStaged() {
    for s in HeatStatus.allCases where s != .staged {
        expectIllegal(s, .unstage(heat: 1))
    }
}

@Test func armIsIllegalFromEveryStatusButStaged() {
    for s in HeatStatus.allCases where s != .staged {
        expectIllegal(s, .arm(heat: 1))
    }
}

@Test func disarmIsIllegalFromEveryStatusButArmed() {
    for s in HeatStatus.allCases where s != .armed {
        expectIllegal(s, .disarm(heat: 1))
    }
}

@Test func abortIsIllegalFromEveryStatusButArmedOrRunning() {
    for s in HeatStatus.allCases where s != .armed && s != .running {
        expectIllegal(s, .abort(heat: 1))
    }
}

@Test func acceptIsIllegalFromQueuedDoneAndVoided() {
    for s in [HeatStatus.queued, .done, .voided] {
        expectIllegal(s, .acceptPending(heat: 1), pending: typed)
        expectIllegal(s, .acceptTyped(heat: 1, lanes: timerLanes))
    }
}

@Test func voidIsIllegalFromActiveAndVoided() {
    for s in [HeatStatus.staged, .armed, .running, .voided] {
        expectIllegal(s, .void(heat: 1))
    }
}

@Test func restoreIsIllegalUnlessVoided() {
    for s in HeatStatus.allCases where s != .voided {
        expectIllegal(s, .restore(heat: 1))
    }
}

@Test func doneIsNeverReopened() {
    for input in [HeatInput.stage(heat: 1), .arm(heat: 1), .abort(heat: 1), .unstage(heat: 1)] {
        expectIllegal(.done, input)
    }
}

@Test func unknownHeatWarnsAndLeavesBoardUnchanged() {
    let start = board(heat(1, .queued))
    let (b, w) = run(start, .stage(heat: 9))
    #expect(b == start)
    #expect(w == [.unknownHeat(9)])
}


@Test func nextIsFirstQueuedBySequence() {
    let b = HeatBoard(heats: [
        Heat(id: 1, sequence: 1, status: .done),
        Heat(id: 3, sequence: 3, status: .queued),
        Heat(id: 2, sequence: 2, status: .queued),
    ])
    #expect(b.next?.id == 2)
}

@Test func stagingAnotherHeatReturnsStagedHeatToQueued() {
    let (b, w) = run(board(heat(1, .staged), heat(2, .queued)), .stage(heat: 2))
    #expect(status(b, 1) == .queued)
    #expect(status(b, 2) == .staged)
    #expect(w.isEmpty)
}

@Test func nothingCanBeStagedWhileAnotherHeatIsArmed() {
    let start = board(heat(1, .armed), heat(2, .queued))
    let (b, w) = run(start, .stage(heat: 2))
    #expect(b == start)
    #expect(w == [.anotherHeatInProgress(1)])
}

@Test func nothingCanBeStagedWhileAnotherHeatIsRunning() {
    let start = board(heat(1, .running), heat(2, .queued))
    let (b, w) = run(start, .stage(heat: 2))
    #expect(b == start)
    #expect(w == [.anotherHeatInProgress(1)])
}

@Test func armingIsRefusedWhileAnotherHeatIsArmedOrRunning() {
    for s in [HeatStatus.armed, .running] {
        let start = board(heat(1, s), heat(2, .staged))
        let (b, w) = run(start, .arm(heat: 2))
        #expect(b == start)
        #expect(w == [.anotherHeatInProgress(1)])
    }
}

@Test func saveTypedIsIllegalFromQueuedDoneAndVoided() {
    for s in [HeatStatus.queued, .done, .voided] {
        expectIllegal(s, .saveTyped(heat: 1, lanes: timerLanes))
    }
}

@Test func typedTimesAreSavedAsPendingAndHeatStaysPut() {
    for s in [HeatStatus.staged, .armed, .running] {
        let (b, _) = run(board(heat(1, s)), .saveTyped(heat: 1, lanes: timerLanes))
        #expect(status(b) == s)
        #expect(b.heat(1)?.pending == typed)
        #expect(b.heat(1)?.hasAcceptedRuns == false)
    }
}

@Test func timerResultIsSavedAsPendingWhileArmedOrRunning() {
    for s in [HeatStatus.armed, .running] {
        let (b, w) = run(board(heat(1, s)), .timerResult(lanes: timerLanes))
        #expect(status(b) == s)
        #expect(b.heat(1)?.pending == PendingResult(source: .timer, lanes: timerLanes))
        #expect(w.isEmpty)
    }
}

@Test func nothingCountsUntilAccepted() {
    let (b, _) = run(board(heat(1, .armed)), .timerResult(lanes: timerLanes))
    #expect(b.heat(1)?.hasAcceptedRuns == false)
    #expect(status(b) != .done)
}

@Test func acceptPendingWithoutPendingResultWarns() {
    let start = board(heat(1, .armed))
    let (b, w) = run(start, .acceptPending(heat: 1))
    #expect(b == start)
    #expect(w == [.noPendingResult])
}

@Test func savedPendingResultCanBeAcceptedFromStaged() {
    let timer = PendingResult(source: .timer, lanes: timerLanes)
    let (b, w) = run(board(heat(1, .staged, pending: timer)), .acceptPending(heat: 1))
    #expect(status(b) == .done)
    #expect(w.isEmpty)
}

@Test func newTimerResultsAreNotReceivedWhileStaged() {
    let start = board(heat(1, .staged))
    let (b, w) = run(start, .timerResult(lanes: timerLanes))
    #expect(b == start)
    #expect(w == [.resultDiscardedBeforeArmed])
}

@Test func abortReturnsToStagedAndDropsPendingResult() {
    let timer = PendingResult(source: .timer, lanes: timerLanes)
    for s in [HeatStatus.armed, .running] {
        let (b, _) = run(board(heat(1, s, pending: timer)), .abort(heat: 1))
        #expect(status(b) == .staged)
        #expect(b.heat(1)?.pending == nil)
        #expect(b.heat(1)?.hasAcceptedRuns == false)
    }
}

@Test func disarmKeepsSavedPendingResult() {
    let (b, _) = run(board(heat(1, .armed, pending: typed)), .disarm(heat: 1))
    #expect(b.heat(1)?.pending == typed)
}

@Test func armedHeatWithoutGateReportStaysArmedUntilResultArrives() {
    var (b, _) = run(board(heat(1, .armed)), .timerResult(lanes: timerLanes))
    #expect(status(b) == .armed)
    (b, _) = run(b, .acceptPending(heat: 1))
    #expect(status(b) == .done)
}

@Test func restoreIsUnconditionalEvenWhenAnotherHeatIsActive() {
    let (b, w) = run(board(heat(1, .voided, accepted: true), heat(2, .running)), .restore(heat: 1))
    #expect(status(b, 1) == .done)
    #expect(status(b, 2) == .running)
    #expect(w.isEmpty)
}

@Test func crashRestoreReturnsArmedAndRunningToStagedKeepingPending() {
    for s in [HeatStatus.armed, .running] {
        let (b, _) = run(board(heat(1, s, pending: typed)), .crashRestore)
        #expect(status(b) == .staged)
        #expect(b.heat(1)?.pending == typed)
    }
}

@Test func crashRestoreLeavesOtherStatusesAlone() {
    let start = board(
        heat(1, .queued), heat(2, .staged), heat(3, .done, accepted: true), heat(4, .voided))
    let (b, w) = run(start, .crashRestore)
    #expect(b == start)
    #expect(w.isEmpty)
}


@Test func resultBeforeArmingIsDiscardedWithWarning() {
    let start = board(heat(1, .staged))
    let (b, w) = run(start, .timerResult(lanes: timerLanes))
    #expect(b.heat(1)?.pending == nil)
    #expect(w == [.resultDiscardedBeforeArmed])
}

@Test func lateResendFromPreviousHeatCannotLandOnNextArmedHeatBeforeArming() {
    let (b, w) = run(board(heat(1, .done, accepted: true), heat(2, .staged)), .timerResult(lanes: otherLanes))
    #expect(b.heat(2)?.pending == nil)
    #expect(w == [.resultDiscardedBeforeArmed])
}

@Test func resultWhenNoHeatIsArmedOrRunningWarns() {
    let start = board(heat(1, .done, accepted: true), heat(2, .queued))
    let (b, w) = run(start, .timerResult(lanes: timerLanes))
    #expect(b == start)
    #expect(w == [.resultIgnoredNotArmed])
}

@Test func secondResultBeforeAcceptKeepsFirstAndWarns() {
    var (b, _) = run(board(heat(1, .armed)), .timerResult(lanes: timerLanes))
    let w: [HeatWarning]
    (b, w) = run(b, .timerResult(lanes: otherLanes))
    #expect(b.heat(1)?.pending == PendingResult(source: .timer, lanes: timerLanes))
    #expect(w == [.duplicateResultKeptFirst])
}

@Test func gateOpenedWithNoArmedHeatWarns() {
    let start = board(heat(1, .staged))
    let (b, w) = run(start, .timerGateOpened)
    #expect(b == start)
    #expect(w == [.gateIgnoredNotArmed])
}


@Test func rerunBeforeAcceptanceAbortsToStagedAndCanBeArmedAgain() {
    var (b, _) = run(board(heat(1, .running, pending: typed)), .abort(heat: 1))
    (b, _) = run(b, .arm(heat: 1))
    #expect(status(b) == .armed)
    #expect(b.heat(1)?.pending == nil)
}

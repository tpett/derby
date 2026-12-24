import Testing

@testable import DerbyCore

private let pending = PendingResult(
    source: .manual, lanes: [LaneResult(lane: 1, timeUs: 3_000_000, outcome: .finished)])

private func board(_ status: HeatStatus, pending: PendingResult?) -> HeatBoard {
    HeatBoard(
        heats: [
            Heat(
                id: 1, sequence: 1, status: status, pending: pending,
                hasAcceptedRuns: status == .done)
        ])
}

@Suite struct HeatDiscardPendingTests {
    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func discardClearsThePendingResultAndKeepsTheStatus(status: HeatStatus) {
        let (after, warnings) = HeatMachine.reduce(
            board(status, pending: pending), .discardPending(heat: 1))
        #expect(warnings.isEmpty)
        #expect(after.heat(1)?.status == status)
        #expect(after.heat(1)?.pending == nil)
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func discardWithNothingPendingWarnsAndChangesNothing(status: HeatStatus) {
        let start = board(status, pending: nil)
        let (after, warnings) = HeatMachine.reduce(start, .discardPending(heat: 1))
        #expect(after == start)
        #expect(warnings == [.noPendingResult])
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func discardIsIllegalOutsideStagedArmedAndRunning(status: HeatStatus) {
        let start = board(status, pending: pending)
        let (after, warnings) = HeatMachine.reduce(start, .discardPending(heat: 1))
        #expect(after == start)
        #expect(warnings == [.illegalTransition(from: status)])
    }

    @Test func discardOfAnUnknownHeatWarns() {
        let start = board(.staged, pending: pending)
        let (after, warnings) = HeatMachine.reduce(start, .discardPending(heat: 9))
        #expect(after == start)
        #expect(warnings == [.unknownHeat(9)])
    }
}

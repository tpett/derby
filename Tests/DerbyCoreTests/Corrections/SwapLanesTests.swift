import Testing

@testable import DerbyCore

@Suite struct CorrectionSwapLanesTests {
    @Test(arguments: [HeatStatus.queued, .staged])
    func swapBeforeRunExchangesTheTwoLanes(status: HeatStatus) throws {
        let lanes = try Corrections.swapBeforeRun(lineup(status: status), 1, 3)
        #expect(lanes == [carC, carB, carA, carD])
    }

    @Test func swapBeforeRunIsSymmetricAndMovesACarIntoAnEmptyLane() throws {
        let source = lineup(status: .queued, lanes: [carA, nil, carC, carD])
        let forward = try Corrections.swapBeforeRun(source, 1, 2)
        #expect(forward == [nil, carA, carC, carD])
        #expect(try Corrections.swapBeforeRun(source, 2, 1) == forward)
    }

    @Test(arguments: [HeatStatus.armed, .running, .done, .voided])
    func swapBeforeRunRefusesOtherStates(status: HeatStatus) {
        #expect(throws: CorrectionError.swapNotAllowed(status)) {
            try Corrections.swapBeforeRun(lineup(status: status), 1, 2)
        }
    }

    @Test(arguments: [(1, 1), (0, 2), (1, 5), (-1, 2)])
    func swapRejectsSameOrOutOfRangeLanes(a: Int, b: Int) {
        #expect(throws: CorrectionError.self) {
            try Corrections.swapBeforeRun(lineup(status: .queued), a, b)
        }
        #expect(throws: CorrectionError.self) {
            try Corrections.swapAfterRun(lineup(status: .done), a, b, runs: [], heats: [])
        }
    }

    @Test func swapAfterRunMovesEachTimeToTheCarReallyInThatLane() throws {
        let source = lineup(status: .done)
        let runs = [
            acceptedRun(lane: 1, entry: carA, us: 3_100_000),
            acceptedRun(lane: 2, entry: carB, us: 3_200_000),
            acceptedRun(lane: 3, entry: carC, us: 3_300_000),
            acceptedRun(attempt: 2, lane: 1, entry: carA, us: 3_150_000),
            acceptedRun(heat: 2, lane: 1, entry: carA, us: 3_400_000),
        ]
        let plan = try Corrections.swapAfterRun(source, 1, 2, runs: runs, heats: [source.heat])
        #expect(plan.lanes == [carB, carA, carC, carD])
        #expect(
            plan.reassignments == [
                RunReassignment(heatID: 1, attempt: 1, lane: 1, from: carA, to: carB),
                RunReassignment(heatID: 1, attempt: 2, lane: 1, from: carA, to: carB),
                RunReassignment(heatID: 1, attempt: 1, lane: 2, from: carB, to: carA),
            ])
        #expect(plan.needsMakeUp.isEmpty)
    }

    @Test func swapAfterRunIsIndependentOfRunOrder() throws {
        let source = lineup(status: .done)
        let runs = [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB),
            acceptedRun(attempt: 2, lane: 1, entry: carA),
        ]
        let forward = try Corrections.swapAfterRun(source, 1, 2, runs: runs, heats: [source.heat])
        let backward = try Corrections.swapAfterRun(
            source, 1, 2, runs: runs.reversed(), heats: [source.heat])
        #expect(forward == backward)
    }

    @Test func swapAfterRunFlagsCarsLeftWithTwoRunsInOneLaneAndNoneInAnother() throws {
        let source = lineup(status: .done)
        let earlier = Heat(id: 2, sequence: 2, status: .done, hasAcceptedRuns: true)
        let runs = [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB),
            acceptedRun(heat: 2, lane: 2, entry: carA, at: 0),
        ]
        let plan = try Corrections.swapAfterRun(
            source, 1, 2, runs: runs, heats: [source.heat, earlier])
        #expect(plan.needsMakeUp == [MakeUpNeed(entry: carA, lanes: [1])])
    }

    @Test func swapAfterRunFlagsBothCarsWhenBothAreLeftDuplicated() throws {
        let source = lineup(status: .done)
        let other = Heat(id: 2, sequence: 2, status: .done, hasAcceptedRuns: true)
        let runs = [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB),
            acceptedRun(heat: 2, lane: 2, entry: carA), acceptedRun(heat: 2, lane: 1, entry: carB),
        ]
        let plan = try Corrections.swapAfterRun(source, 1, 2, runs: runs, heats: [source.heat, other])
        #expect(
            plan.needsMakeUp == [
                MakeUpNeed(entry: carA, lanes: [1]), MakeUpNeed(entry: carB, lanes: [2]),
            ])
    }

    @Test func swapAfterRunDoesNotFlagWithoutADuplicateLane() throws {
        let source = lineup(status: .done)
        let runs = [acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB)]
        let plan = try Corrections.swapAfterRun(source, 1, 2, runs: runs, heats: [source.heat])
        #expect(plan.needsMakeUp.isEmpty)
    }

    @Test func swapAfterRunIgnoresDuplicatesInVoidedOrNonCountingHeats() throws {
        let source = lineup(status: .done)
        let voided = Heat(id: 2, sequence: 2, status: .voided, hasAcceptedRuns: true)
        let nonCounting = Heat(id: 3, sequence: 3, counts: false, status: .done, hasAcceptedRuns: true)
        let runs = [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB),
            acceptedRun(heat: 2, lane: 2, entry: carA), acceptedRun(heat: 3, lane: 2, entry: carA),
        ]
        let plan = try Corrections.swapAfterRun(
            source, 1, 2, runs: runs, heats: [source.heat, voided, nonCounting])
        #expect(plan.needsMakeUp.isEmpty)
    }

    @Test func swapAfterRunInANonCountingHeatNeverFlags() throws {
        let source = lineup(status: .done, stage: .runoff, counts: false)
        let other = Heat(id: 2, sequence: 2, status: .done, hasAcceptedRuns: true)
        let runs = [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carB),
            acceptedRun(heat: 2, lane: 2, entry: carA),
        ]
        let plan = try Corrections.swapAfterRun(source, 1, 2, runs: runs, heats: [source.heat, other])
        #expect(plan.needsMakeUp.isEmpty)
        #expect(plan.reassignments.count == 2)
    }

    @Test(arguments: [HeatStatus.queued, .staged, .armed, .running, .voided])
    func swapAfterRunNeedsADoneHeat(status: HeatStatus) {
        #expect(throws: CorrectionError.swapNotAllowed(status)) {
            try Corrections.swapAfterRun(lineup(status: status), 1, 2, runs: [], heats: [])
        }
    }

    @Test func swapAfterRunNeedsACarInBothLanes() {
        let source = lineup(status: .done, lanes: [carA, nil, carC, carD])
        #expect(throws: CorrectionError.noCarInLane(2)) {
            try Corrections.swapAfterRun(source, 1, 2, runs: [], heats: [])
        }
    }

    @Test(arguments: [0, 1, 5])
    func swapsRejectUnsupportedLaneCountsBeforeAnythingElse(laneCount: Int) {
        let bad = lineup(status: .armed, lanes: carIDs(laneCount))
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try Corrections.swapBeforeRun(bad, 1, 2)
        }
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try Corrections.swapAfterRun(bad, 1, 2, runs: [], heats: [])
        }
    }

    @Test func swapOnAThreeLaneTrackAcceptsOnlyThreeLanes() throws {
        let three = lineup(status: .queued, lanes: carIDs(3))
        #expect(try Corrections.swapBeforeRun(three, 1, 3) == [EntryID(3), EntryID(2), EntryID(1)])
        #expect(throws: CorrectionError.invalidLanes(1, 4)) {
            try Corrections.swapBeforeRun(three, 1, 4)
        }
        let done = lineup(status: .done, lanes: carIDs(3))
        let plan = try Corrections.swapAfterRun(
            done, 2, 3,
            runs: [acceptedRun(lane: 2, entry: carB), acceptedRun(lane: 3, entry: carC)],
            heats: [done.heat])
        #expect(plan.lanes == [carA, carC, carB])
        #expect(plan.reassignments.count == 2)
    }

    @Test func swapOfEmptyLineupLanesBeforeARunChangesNothing() throws {
        let empty = lineup(status: .queued, lanes: [nil, nil, nil, nil])
        #expect(try Corrections.swapBeforeRun(empty, 1, 2) == [nil, nil, nil, nil])
        #expect(throws: CorrectionError.noCarInLane(1)) {
            try Corrections.swapAfterRun(
                lineup(status: .done, lanes: [nil, nil, nil, nil]), 1, 2, runs: [], heats: [])
        }
    }
}

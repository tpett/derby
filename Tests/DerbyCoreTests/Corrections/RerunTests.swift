import Testing

@testable import DerbyCore

@Suite struct CorrectionRerunTests {
    @Test(arguments: [HeatStatus.armed, .running])
    func rerunArmedOrRunningHeatAbortsItBackToStaged(status: HeatStatus) throws {
        let plan = try Corrections.rerunHeat(lineup(heat: 7, status: status), sequence: 9)
        #expect(plan == .abort(heatID: 7))
    }

    @Test func rerunStagedHeatDiscardsItsPendingResult() throws {
        let plan = try Corrections.rerunHeat(lineup(heat: 7, status: .staged), sequence: 9)
        #expect(plan == .discardPending(heatID: 7))
    }

    @Test func rerunStagedHeatWithNothingPendingThrows() {
        #expect(throws: CorrectionError.notRerunnable(.staged)) {
            try Corrections.rerunHeat(lineup(status: .staged, pending: false), sequence: 9)
        }
    }

    @Test func rerunDoneHeatWithNoCarsThrows() {
        #expect(throws: CorrectionError.emptyLineup) {
            try Corrections.rerunHeat(
                lineup(status: .done, lanes: [nil, nil, nil, nil]), sequence: 9)
        }
    }

    @Test func rerunOneCarFromAnEmptyLineupThrows() {
        #expect(throws: CorrectionError.carNotInHeat(carA)) {
            try Corrections.rerunCar(
                carA, in: lineup(status: .done, lanes: [nil, nil, nil, nil]), sequence: 9)
        }
    }

    @Test(arguments: [2, 3, 4])
    func rerunOnAnyTrackSizeKeepsEveryLane(laneCount: Int) throws {
        let lanes = carIDs(laneCount)
        let plan = try Corrections.rerunHeat(lineup(status: .done, lanes: lanes), sequence: 3)
        guard case .oneOff(let heat) = plan else {
            Issue.record("expected one-off")
            return
        }
        #expect(heat.lanes == lanes)
        let single = try Corrections.rerunCar(
            EntryID(2), in: lineup(status: .done, lanes: lanes), sequence: 3)
        #expect(single.lanes == lanes.map { $0 == EntryID(2) ? $0 : nil })
    }

    @Test(arguments: [0, 1, 5])
    func rerunPlannersRejectUnsupportedLaneCountsBeforeAnythingElse(laneCount: Int) {
        let bad = lineup(status: .queued, lanes: carIDs(laneCount))
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try Corrections.rerunHeat(bad, sequence: 1)
        }
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try Corrections.rerunCar(carA, in: bad, sequence: 1)
        }
    }

    @Test(arguments: [HeatStage.main, .runoff, .champion, .championRunoff], [true, false])
    func rerunDoneHeatBuildsOneOffWithSameLanesStageAndCounts(stage: HeatStage, counts: Bool) throws {
        let source = lineup(
            status: .done, stage: stage, counts: counts, group: "open",
            lanes: [carA, nil, carC, carD])
        let plan = try Corrections.rerunHeat(source, sequence: 12)
        #expect(
            plan
                == .oneOff(
                    PlannedHeat(
                        groupKey: "open", stage: stage, kind: .oneOff, sequence: 12, counts: counts,
                        lanes: [carA, nil, carC, carD])))
    }

    @Test(arguments: [HeatStatus.queued, .voided])
    func rerunHeatRefusesHeatsThatNeverRan(status: HeatStatus) {
        #expect(throws: CorrectionError.notRerunnable(status)) {
            try Corrections.rerunHeat(lineup(status: status), sequence: 2)
        }
    }

    @Test(arguments: [HeatStage.main, .runoff, .champion, .championRunoff], [true, false])
    func rerunOneCarKeepsItsLaneStageAndCounts(stage: HeatStage, counts: Bool) throws {
        let source = lineup(status: .done, stage: stage, counts: counts, group: "official")
        let plan = try Corrections.rerunCar(carC, in: source, sequence: 5)
        #expect(
            plan
                == PlannedHeat(
                    groupKey: "official", stage: stage, kind: .oneOff, sequence: 5, counts: counts,
                    lanes: [nil, nil, carC, nil]))
    }

    @Test func rerunOneCarThatIsNotInTheHeatThrows() {
        #expect(throws: CorrectionError.carNotInHeat(EntryID(99))) {
            try Corrections.rerunCar(EntryID(99), in: lineup(status: .done), sequence: 5)
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .armed, .running, .voided])
    func rerunOneCarNeedsADoneHeat(status: HeatStatus) {
        #expect(throws: CorrectionError.notRerunnable(status)) {
            try Corrections.rerunCar(carA, in: lineup(status: status), sequence: 5)
        }
    }
}

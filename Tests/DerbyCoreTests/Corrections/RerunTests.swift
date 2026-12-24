import Testing

@testable import DerbyCore

@Test(arguments: [HeatStatus.staged, .armed, .running])
func rerunBeforeAcceptRetriesTheSameHeat(status: HeatStatus) throws {
    let plan = try Corrections.rerunHeat(lineup(heat: 7, status: status), sequence: 9)
    #expect(plan == .retry(heatID: 7))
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

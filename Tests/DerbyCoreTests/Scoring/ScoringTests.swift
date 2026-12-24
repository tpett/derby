import Testing

@testable import DerbyCore

private let car = EntryID(1)

private func heatList(_ heats: Heat...) -> [Heat] { heats }

private func run(
    heat: Int = 1, attempt: Int = 1, lane: Int, us: Int?, outcome: LaneOutcome = .finished,
    entry: EntryID = car, at: Int64? = 1
) -> Run {
    Run(
        heatID: heat, attempt: attempt, lane: lane, entryID: entry, timeUs: us, outcome: outcome,
        acceptedAt: at)
}

private func dnf(lane: Int, heat: Int = 1, entry: EntryID = car) -> Run {
    run(heat: heat, lane: lane, us: nil, outcome: .dnf, entry: entry)
}

private func fourLanes(_ times: [Int?]) -> [Run] {
    times.enumerated().map { i, t in
        t.map { run(lane: i + 1, us: $0) } ?? dnf(lane: i + 1)
    }
}

private let mainHeat = Heat(id: 1, sequence: 1, status: .done)

private func score(
    _ runs: [Run], lanes: Int = 4, drop: Bool = true, heats: [Heat] = [mainHeat]
) -> CarScore {
    Scoring.score(entry: car, runs: runs, heats: heats, laneCount: lanes, dropSlowest: drop)
}

@Test func exampleDropsSlowestAndAverages() {
    let s = score(fourLanes([3_041_200, 3_054_400, 3_039_100, 3_100_200]))
    #expect(s.state == .complete(Average(hundredMicros: 30_449)))
}

@Test func exampleDropsOneUnfinishedRun() {
    let s = score(fourLanes([3_050_000, 3_060_000, nil, 3_070_000]))
    #expect(s.state == .complete(Average(hundredMicros: 30_600)))
}

@Test func exampleTwoUnfinishedIsIncomplete() {
    let s = score(fourLanes([3_050_000, nil, nil, 3_070_000]))
    #expect(s.state == .incomplete(finished: 2, average: Average(hundredMicros: 30_600)))
}

@Test(arguments: [LaneOutcome.dnf, .jumpedRail, .disabled])
func anyUnfinishedOutcomeCountsAsTheDroppedRun(outcome: LaneOutcome) {
    let runs = [
        run(lane: 1, us: 3_000_000), run(lane: 2, us: 3_000_000),
        run(lane: 3, us: nil, outcome: outcome), run(lane: 4, us: 3_000_000),
    ]
    #expect(score(runs).state == .complete(Average(hundredMicros: 30_000)))
}

@Test func unfinishedRunIsDroppedEvenWhenFinishedOnesAreSlower() {
    let s = score(fourLanes([9_000_000, 1_000_000, nil, 2_000_000]))
    #expect(s.state == .complete(Average(hundredMicros: 40_000)))
}

@Test func dropSlowestOffAveragesAllRuns() {
    let s = score(fourLanes([3_000_000, 3_000_000, 3_000_000, 4_000_000]), drop: false)
    #expect(s.state == .complete(Average(hundredMicros: 32_500)))
}

@Test func dropSlowestOffMakesAnyUnfinishedRunIncomplete() {
    let s = score(fourLanes([3_000_000, 3_000_000, 3_000_000, nil]), drop: false)
    #expect(s.state == .incomplete(finished: 3, average: Average(hundredMicros: 30_000)))
}

@Test func twoLaneTrackDropsToSingleTime() {
    let runs = [run(lane: 1, us: 3_100_000), run(lane: 2, us: 3_300_000)]
    #expect(score(runs, lanes: 2).state == .complete(Average(hundredMicros: 31_000)))
}

@Test func twoLaneTrackWithOneUnfinishedUsesTheFinishedTime() {
    let runs = [run(lane: 1, us: 3_100_000), dnf(lane: 2)]
    #expect(score(runs, lanes: 2).state == .complete(Average(hundredMicros: 31_000)))
}

@Test func twoLaneTrackBothUnfinishedIsIncompleteWithNoAverage() {
    let runs = [dnf(lane: 1), dnf(lane: 2)]
    #expect(score(runs, lanes: 2).state == .incomplete(finished: 0, average: nil))
}

@Test func roundsHalfUpAtFourDecimals() {
    // sum 9_000_150 / 3 = 3_000_050 us = 30_000.5 units
    let runs = [run(lane: 1, us: 3_000_000), run(lane: 2, us: 3_000_050), run(lane: 3, us: 3_000_100)]
    #expect(
        score(runs, lanes: 3, drop: false).state == .complete(Average(hundredMicros: 30_001)))
}

@Test func justBelowHalfRoundsDown() {
    let runs = [run(lane: 1, us: 3_000_000), run(lane: 2, us: 3_000_049), run(lane: 3, us: 3_000_100)]
    #expect(
        score(runs, lanes: 3, drop: false).state == .complete(Average(hundredMicros: 30_000)))
}

@Test func exactHalfOfTwoRunsRoundsUp() {
    let runs = [run(lane: 1, us: 3_000_000), run(lane: 2, us: 3_000_100)]
    #expect(
        score(runs, lanes: 2, drop: false).state == .complete(Average(hundredMicros: 30_001)))
}

@Test func hugeTimesDoNotOverflow() {
    let big = Int.max / 2
    let runs = [run(lane: 1, us: big), run(lane: 2, us: big), run(lane: 3, us: big)]
    let s = score(runs, lanes: 3, drop: false)
    #expect(s.state == .complete(Average(hundredMicros: (big + 50) / 100)))
}

@Test func negativeTimeIsNotAFinishedRun() {
    let runs = [run(lane: 1, us: -5), run(lane: 2, us: 3_000_000)]
    #expect(
        score(runs, lanes: 2, drop: false).state
            == .incomplete(finished: 1, average: Average(hundredMicros: 30_000)))
}

@Test(arguments: 0...3)
func missingLaneIsProvisionalWithNothingDropped(finishedLanes: Int) {
    let runs = (0..<finishedLanes).map { $0 + 1 }.map { run(lane: $0, us: 3_000_000 + $0 * 100_000) }
    let s = score(runs)
    let expectedAverage: Average? =
        finishedLanes == 0
        ? nil : Average(hundredMicros: 30_000 + 500 * (finishedLanes + 1))
    #expect(s.state == .provisional(finished: finishedLanes, average: expectedAverage))
}

@Test func provisionalIgnoresUnfinishedRunsInTheAverage() {
    let runs = [run(lane: 1, us: 3_000_000), dnf(lane: 2)]
    #expect(
        score(runs).state == .provisional(finished: 1, average: Average(hundredMicros: 30_000)))
}

@Test func aRunCountsOnlyForItsOwnLane() {
    let runs = [
        run(lane: 1, us: 3_000_000), run(attempt: 2, lane: 1, us: 3_000_000, at: 2),
        run(lane: 2, us: 3_000_000), run(lane: 3, us: 3_000_000),
    ]
    #expect(score(runs).state == .provisional(finished: 3, average: Average(hundredMicros: 30_000)))
}

@Test func runForALaneBeyondTheTrackDoesNotComplete() {
    let runs = (1...3).map { run(lane: $0, us: 3_000_000) } + [run(lane: 5, us: 3_000_000)]
    #expect(score(runs).state == .provisional(finished: 3, average: Average(hundredMicros: 30_000)))
}

@Test func otherEntriesRunsAreIgnored() {
    let other = EntryID(2)
    let runs =
        fourLanes([3_000_000, 3_000_000, 3_000_000, 3_000_000])
        + [run(lane: 1, us: 1_000_000, entry: other, at: 9)]
    #expect(score(runs).state == .complete(Average(hundredMicros: 30_000)))
}

@Test func latestAcceptedRunReplacesEarlier() {
    let runs =
        fourLanes([3_000_000, 3_000_000, 3_000_000, 3_000_000]) + [
            run(heat: 2, lane: 1, us: 2_000_000, at: 5)
        ]
    let heats = heatList(mainHeat, Heat(id: 2, kind: .oneOff, sequence: 2, status: .done))
    #expect(
        score(runs, heats: heats).state == .complete(Average(hundredMicros: 26_667)))
}

@Test func replacementOrderIsByAcceptedAtNotArrival() {
    let late = run(heat: 2, lane: 1, us: 2_000_000, at: 5)
    let early = run(heat: 1, lane: 1, us: 9_000_000, at: 1)
    let heats = heatList(mainHeat, Heat(id: 2, kind: .oneOff, sequence: 2, status: .done))
    let key = CountingKey(entry: car, stage: .main, lane: 1)
    let forward = Scoring.countingRuns(runs: [early, late], heats: heats)
    let backward = Scoring.countingRuns(runs: [late, early], heats: heats)
    #expect(forward[key]?.timeUs == 2_000_000)
    #expect(backward[key]?.timeUs == 2_000_000)
}

@Test func voidingTheReplacementBringsBackTheNextLatestRun() {
    let original = run(heat: 1, lane: 1, us: 3_000_000, at: 1)
    let replacement = run(heat: 2, lane: 1, us: 2_000_000, at: 5)
    var voided = Heat(id: 2, kind: .oneOff, sequence: 2, status: .voided)
    let key = CountingKey(entry: car, stage: .main, lane: 1)
    let heats = heatList(mainHeat, voided)
    #expect(Scoring.countingRuns(runs: [original, replacement], heats: heats)[key]?.timeUs == 3_000_000)
    voided.status = .done
    let restored = heatList(mainHeat, voided)
    #expect(
        Scoring.countingRuns(runs: [original, replacement], heats: restored)[key]?.timeUs
            == 2_000_000)
}

@Test func voidedHeatWithNoOtherRunLeavesLaneMissing() {
    let heats = heatList(Heat(id: 1, sequence: 1, status: .voided))
    #expect(Scoring.countingRuns(runs: [run(lane: 1, us: 3_000_000)], heats: heats).isEmpty)
}

@Test func pendingRunsDoNotCount() {
    let heats = heatList(mainHeat)
    let pending = run(lane: 1, us: 3_000_000, at: nil)
    #expect(Scoring.countingRuns(runs: [pending], heats: heats).isEmpty)
}

@Test func pendingRunDoesNotReplaceAcceptedRun() {
    let heats = heatList(mainHeat, Heat(id: 2, kind: .oneOff, sequence: 2, status: .staged))
    let accepted = run(lane: 1, us: 3_000_000)
    let pending = run(heat: 2, lane: 1, us: 1_000_000, at: nil)
    let key = CountingKey(entry: car, stage: .main, lane: 1)
    #expect(Scoring.countingRuns(runs: [accepted, pending], heats: heats)[key]?.timeUs == 3_000_000)
}

@Test func nonCountingHeatRunsAreNotChosen() {
    let heats = heatList(Heat(id: 1, sequence: 1, counts: false, status: .done))
    #expect(Scoring.countingRuns(runs: [run(lane: 1, us: 3_000_000)], heats: heats).isEmpty)
}

@Test func runInUnknownHeatIsIgnored() {
    #expect(Scoring.countingRuns(runs: [run(heat: 9, lane: 1, us: 3_000_000)], heats: []).isEmpty)
}

@Test(arguments: [HeatStage.runoff, .champion, .championRunoff])
func otherStagesNeverEnterMainAverages(stage: HeatStage) {
    let runs =
        fourLanes([3_000_000, 3_000_000, 3_000_000, 3_000_000]) + [
            run(heat: 2, lane: 1, us: 1_000_000, at: 9)
        ]
    let heats = heatList(mainHeat, Heat(id: 2, stage: stage, kind: .oneOff, sequence: 2, status: .done))
    #expect(score(runs, heats: heats).state == .complete(Average(hundredMicros: 30_000)))
}

@Test func championStageReadsOnlyChampionRuns() {
    let runs = [
        run(heat: 1, lane: 1, us: 3_000_000), run(heat: 2, lane: 1, us: 2_000_000),
        run(heat: 2, lane: 2, us: 2_100_000),
    ]
    let heats = heatList(mainHeat, Heat(id: 2, stage: .champion, sequence: 2, status: .done))
    let s = Scoring.score(
        entry: car, runs: runs, heats: heats, stage: .champion, laneCount: 2, dropSlowest: true)
    #expect(s.state == .complete(Average(hundredMicros: 20_000)))
}

@Test func placesShareEqualTimesAndSkipNext() {
    let lanes = [
        LaneResult(lane: 1, timeUs: 3_000_000, outcome: .finished),
        LaneResult(lane: 2, timeUs: 3_100_000, outcome: .finished),
        LaneResult(lane: 3, timeUs: 3_100_000, outcome: .finished),
        LaneResult(lane: 4, timeUs: 3_200_000, outcome: .finished),
    ]
    #expect(Scoring.places(in: lanes) == [1: 1, 2: 2, 3: 2, 4: 4])
}

@Test func unfinishedLanesHaveNoPlace() {
    let lanes = [
        LaneResult(lane: 1, timeUs: nil, outcome: .jumpedRail),
        LaneResult(lane: 2, timeUs: 3_000_000, outcome: .finished),
        LaneResult(lane: 3, timeUs: nil, outcome: .dnf),
        LaneResult(lane: 4, timeUs: nil, outcome: .disabled),
    ]
    #expect(Scoring.places(in: lanes) == [2: 1])
}

@Test func fastestSingleRunIsLowestCountingTime() {
    let runs = fourLanes([3_000_000, 2_500_000, nil, 3_100_000])
    let counting = Array(Scoring.countingRuns(runs: runs, heats: [mainHeat]).values)
    #expect(Scoring.fastestSingleRun(in: counting)?.timeUs == 2_500_000)
}

@Test func fastestSingleRunIgnoresReplacedAndRunoffRuns() {
    let runs = [
        run(heat: 1, lane: 1, us: 1_000_000, at: 1), run(heat: 2, lane: 1, us: 3_000_000, at: 2),
        run(heat: 3, lane: 2, us: 500_000, at: 3),
    ]
    let heats = heatList(
        mainHeat, Heat(id: 2, kind: .oneOff, sequence: 2, status: .done),
        Heat(id: 3, stage: .runoff, sequence: 3, counts: false, status: .done))
    let counting = Array(Scoring.countingRuns(runs: runs, heats: heats).values)
    #expect(Scoring.fastestSingleRun(in: counting)?.timeUs == 3_000_000)
}

@Test func fastestSingleRunIsNilWithoutFinishedRuns() {
    #expect(Scoring.fastestSingleRun(in: [dnf(lane: 1)]) == nil)
    #expect(Scoring.fastestSingleRun(in: []) == nil)
}

@Test func jumpedRailCountIncludesReplacedRunsAndAllStages() {
    let runs = [
        run(heat: 1, lane: 1, us: nil, outcome: .jumpedRail, at: 1),
        run(heat: 2, lane: 1, us: 3_000_000, at: 2),
        run(heat: 3, lane: 2, us: nil, outcome: .jumpedRail, at: 3),
        run(heat: 1, lane: 3, us: nil, outcome: .dnf, at: 1),
        run(heat: 1, lane: 4, us: nil, outcome: .jumpedRail, entry: EntryID(2), at: 1),
    ]
    #expect(Scoring.jumpedRailCount(entry: car, runs: runs) == 2)
}

@Test func jumpedRailCountIncludesUnacceptedAttempts() {
    let runs = [
        run(attempt: 1, lane: 1, us: nil, outcome: .jumpedRail, at: nil),
        run(attempt: 2, lane: 1, us: nil, outcome: .jumpedRail, at: nil),
        run(attempt: 1, lane: 2, us: nil, outcome: .jumpedRail, entry: EntryID(2), at: nil),
    ]
    #expect(Scoring.jumpedRailCount(entry: car, runs: runs) == 2)
}

@Test func twoLaneTrackDropsTheSlowerOfTwoFinishedRuns() {
    let runs = [run(lane: 1, us: 3_300_000), run(lane: 2, us: 3_100_000)]
    #expect(score(runs, lanes: 2).state == .complete(Average(hundredMicros: 31_000)))
}

@Test func equalAcceptedAtResolvesIndependentOfInputOrder() {
    let heats = heatList(mainHeat, Heat(id: 2, kind: .oneOff, sequence: 2, status: .done))
    let a = run(heat: 1, attempt: 1, lane: 1, us: 3_000_000, at: 4)
    let b = run(heat: 1, attempt: 2, lane: 1, us: 3_100_000, at: 4)
    let c = run(heat: 2, attempt: 2, lane: 1, us: 3_200_000, at: 4)
    let key = CountingKey(entry: car, stage: .main, lane: 1)
    for order in [[a, b, c], [c, b, a], [b, a, c], [b, c, a], [a, c, b], [c, a, b]] {
        #expect(Scoring.countingRuns(runs: order, heats: heats)[key] == c)
    }
}

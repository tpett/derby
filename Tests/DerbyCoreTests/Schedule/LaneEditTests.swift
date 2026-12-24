import Testing

@testable import DerbyCore

private func rotation(status: HeatStatus = .queued) -> [HeatLineup] {
    let a = carA
    let b = carB
    let c = carC
    let d = carD
    let lanes: [[EntryID?]] = [[a, b, c, d], [b, c, d, a], [c, d, a, b], [d, a, b, c]]
    return lanes.enumerated().map { lineup(heat: $0.offset + 1, status: status, lanes: $0.element) }
}

private func warnings(
    editing id: Int = 1, to lanes: [EntryID?], lineups: [HeatLineup] = rotation(),
    runs: [Run] = []
) -> [LaneEditWarning] {
    let source = lineups.first { $0.heat.id == id }!
    return LaneEdit.warnings(editing: source, to: lanes, lineups: lineups, runs: runs)
}

@Suite struct ScheduleLaneEditTests {
    @Test func aLaneSwapWarnsAboutEveryCarThatMissesOrRepeatsALane() {
        #expect(
            warnings(to: [carB, carA, carC, carD]) == [
                .missesLane(carA, lane: 1), .repeatsLane(carA, lane: 2),
                .repeatsLane(carB, lane: 1), .missesLane(carB, lane: 2),
            ])
    }

    @Test func anUnchangedLineupWarnsAboutNothing() {
        #expect(warnings(to: [carA, carB, carC, carD]).isEmpty)
    }

    @Test func leavingACarOutMakesItMissItsLane() {
        #expect(warnings(to: [nil, carB, carC, carD]) == [.missesLane(carA, lane: 1)])
    }

    @Test func aCarThatAlreadyHasThatLaneRepeatsIt() {
        var lineups = rotation()
        lineups[0] = lineup(heat: 1, status: .queued, lanes: [nil, carB, carC, carD])
        let done = lineup(heat: 9, status: .done, lanes: [carA, nil, nil, nil])
        let runs = [acceptedRun(heat: 9, lane: 1, entry: carA)]
        #expect(
            warnings(to: [carA, carB, carC, carD], lineups: lineups + [done], runs: runs)
                == [.repeatsLane(carA, lane: 1)])
    }

    @Test func aLaneAnotherQueuedHeatFillsIsNotMissed() {
        var lineups = rotation()
        lineups.append(lineup(heat: 5, status: .queued, kind: .oneOff, lanes: [carA, nil, nil, nil]))
        #expect(warnings(to: [nil, carB, carC, carD], lineups: lineups) == [])
    }

    @Test func aVoidedHeatCoversNothing() {
        var lineups = rotation()
        lineups.append(lineup(heat: 5, status: .voided, kind: .oneOff, lanes: [carA, nil, nil, nil]))
        #expect(
            warnings(to: [nil, carB, carC, carD], lineups: lineups) == [.missesLane(carA, lane: 1)])
    }

    @Test func aDoneHeatCoversOnlyThroughItsAcceptedRuns() {
        var lineups = rotation()
        lineups[0] = lineup(heat: 1, status: .queued, lanes: [nil, carB, carC, carD])
        lineups.append(lineup(heat: 9, status: .done, lanes: [carA, nil, nil, nil]))
        #expect(
            warnings(to: [carA, carB, carC, carD], lineups: lineups, runs: [])
                == [])
    }

    @Test func aHeatThatDoesNotCountWarnsAboutNothing() {
        var lineups = rotation()
        lineups[0] = lineup(
            heat: 1, status: .queued, counts: false, kind: .oneOff, lanes: [carA, carB, carC, carD])
        #expect(warnings(to: [carB, carA, carC, carD], lineups: lineups).isEmpty)
    }

    @Test(arguments: [HeatStage.main, .runoff, .champion, .championRunoff])
    func aSwapWarnsWithinTheEditedHeatsOwnStage(stage: HeatStage) {
        let lanes: [[EntryID?]] = [
            [carA, carB, carC, carD], [carB, carC, carD, carA],
            [carC, carD, carA, carB], [carD, carA, carB, carC],
        ]
        let lineups = lanes.enumerated().map {
            lineup(heat: $0.offset + 1, status: .queued, stage: stage, lanes: $0.element)
        }
        #expect(
            warnings(to: [carB, carA, carC, carD], lineups: lineups) == [
                .missesLane(carA, lane: 1), .repeatsLane(carA, lane: 2),
                .repeatsLane(carB, lane: 1), .missesLane(carB, lane: 2),
            ])
    }

    @Test func otherStagesDoNotCoverALaneOfTheEditedHeat() {
        var lineups = [lineup(heat: 1, status: .queued, stage: .champion, lanes: [carA, nil, nil, nil])]
        lineups.append(lineup(heat: 2, status: .queued, stage: .main, lanes: [carA, nil, nil, nil]))
        #expect(
            warnings(to: [nil, nil, nil, nil], lineups: lineups) == [.missesLane(carA, lane: 1)])
    }

    @Test func aChampionRunDoesNotCoverAMainLane() {
        var lineups = rotation()
        lineups[0] = lineup(heat: 1, status: .queued, lanes: [nil, carB, carC, carD])
        let champion = acceptedRun(heat: 9, lane: 1, entry: carA)
        lineups.append(lineup(heat: 9, status: .done, stage: .champion, lanes: [carA, nil, nil, nil]))
        #expect(warnings(to: [carA, carB, carC, carD], lineups: lineups, runs: [champion]) == [])
    }

    @Test func aThirdAppearanceInAnAlreadyRepeatedLaneStillWarns() {
        var lineups = rotation()
        lineups[0] = lineup(heat: 1, status: .queued, lanes: [nil, carB, carC, carD])
        lineups.append(lineup(heat: 5, status: .queued, kind: .oneOff, lanes: [carA, nil, nil, nil]))
        lineups.append(lineup(heat: 6, status: .queued, kind: .oneOff, lanes: [carA, nil, nil, nil]))
        #expect(
            warnings(to: [carA, carB, carC, carD], lineups: lineups) == [.repeatsLane(carA, lane: 1)])
    }

    @Test func leavingARepeatedLaneAsItIsDoesNotWarnAgain() {
        var lineups = rotation()
        lineups.append(lineup(heat: 5, status: .queued, kind: .oneOff, lanes: [carA, nil, nil, nil]))
        #expect(warnings(to: [carA, carB, carC, nil], lineups: lineups) == [.missesLane(carD, lane: 4)])
    }

    @Test func theOrderOfTheOtherLineupsDoesNotChangeTheWarnings() {
        let forward = warnings(to: [carB, carA, carC, carD], lineups: rotation())
        let reversed = warnings(to: [carB, carA, carC, carD], lineups: rotation().reversed())
        #expect(forward == reversed)
    }

    @Test(arguments: 2...4) func aTwoCarSwapOnAnyLaneCountWarnsAboutBothCars(lanes: Int) {
        let cars = carIDs(lanes)
        let lineups = (0..<lanes).map { heat in
            lineup(heat: heat + 1, status: .queued, lanes: (0..<lanes).map { cars[($0 + heat) % lanes] })
        }
        var swapped = lineups[0].lanes
        swapped.swapAt(0, 1)
        let result = warnings(to: swapped, lineups: lineups)
        #expect(Set(result.map(\.entry)) == [cars[0], cars[1]])
        #expect(result.count == 4)
    }
}

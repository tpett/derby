import Testing

@testable import DerbyCore

private let done = Heat(id: 1, sequence: 1, status: .done, hasAcceptedRuns: true)

private func makeUps(
    runs: [Run], lineups: [HeatLineup] = [], laneCount: Int = 4, first: Int = 20
) throws -> [PlannedHeat] {
    try Corrections.makeUps(
        for: carA, groupKey: "open", laneCount: laneCount, runs: runs,
        lineups: lineups + [HeatLineup(heat: done, groupKey: "level-1", lanes: [carA, carB])],
        firstSequence: first)
}

private func shape(_ heats: [PlannedHeat]) -> [[EntryID?]] { heats.map(\.lanes) }

private func entry(_ cls: RacerClass, level: Int64?) -> Entry {
    Entry(
        id: carA, racerName: "Test Racer", carName: "Test Car", carNumber: 1,
        levelID: level.map(LevelID.init), class: cls, bodyType: .wood)
}

@Suite struct CorrectionMakeUpTests {
    @Test func classChangeMakesUpOnlyTheLanesWithoutACountingRun() throws {
        let heats = try makeUps(runs: [
            acceptedRun(lane: 1, entry: carA), acceptedRun(lane: 2, entry: carA),
        ])
        #expect(shape(heats) == [[nil, nil, carA, nil], [nil, nil, nil, carA]])
        #expect(heats.map(\.sequence) == [20, 21])
        #expect(heats.allSatisfy { $0.groupKey == "open" && $0.counts && $0.kind == .oneOff })
        #expect(heats.allSatisfy { $0.stage == .main })
    }

    @Test func classChangeWithEveryLaneCountedNeedsNothing() throws {
        let runs = (1...4).map { acceptedRun(lane: $0, entry: carA) }
        #expect(try makeUps(runs: runs).isEmpty)
    }

    @Test func classChangeIgnoresRunsThatDoNotCount() throws {
        let voided = Heat(id: 2, sequence: 2, status: .voided, hasAcceptedRuns: true)
        let nonCounting = Heat(id: 3, sequence: 3, counts: false, status: .done, hasAcceptedRuns: true)
        let runoff = Heat(id: 4, stage: .runoff, sequence: 4, status: .done, hasAcceptedRuns: true)
        let runs = [
            acceptedRun(heat: 2, lane: 1, entry: carA), acceptedRun(heat: 3, lane: 2, entry: carA),
            acceptedRun(heat: 4, lane: 3, entry: carA), acceptedRun(lane: 4, entry: carB),
            Run(
                heatID: 1, attempt: 1, lane: 4, entryID: carA, timeUs: 3_000_000, outcome: .finished,
                acceptedAt: nil),
        ]
        let heats = try makeUps(
            runs: runs,
            lineups: [voided, nonCounting, runoff].map { HeatLineup(heat: $0, groupKey: "x", lanes: []) })
        #expect(heats.count == 4)
    }

    @Test func classChangeSkipsLanesAlreadyCoveredByUpcomingCountingHeats() throws {
        let queued = Heat(id: 5, sequence: 5, status: .queued)
        let staged = Heat(id: 6, sequence: 6, status: .staged)
        let running = Heat(id: 7, sequence: 7, status: .running)
        let lineups = [
            HeatLineup(heat: queued, groupKey: "level-1", lanes: [nil, carA, nil, nil]),
            HeatLineup(heat: staged, groupKey: "level-1", lanes: [nil, nil, carA, nil]),
            HeatLineup(heat: running, groupKey: "level-1", lanes: [nil, nil, nil, carA]),
        ]
        #expect(try makeUps(runs: [acceptedRun(lane: 1, entry: carA)], lineups: lineups).isEmpty)
    }

    @Test func upcomingNonCountingOrVoidedHeatsDoNotCoverALane() throws {
        let nonCounting = Heat(id: 5, sequence: 5, counts: false, status: .queued)
        let voided = Heat(id: 6, sequence: 6, status: .voided)
        let lineups = [
            HeatLineup(heat: nonCounting, groupKey: "x", lanes: [nil, carA, nil, nil]),
            HeatLineup(heat: voided, groupKey: "x", lanes: [nil, nil, carA, nil]),
        ]
        let heats = try makeUps(runs: [], lineups: lineups)
        #expect(heats.count == 4)
    }

    @Test(arguments: [0, 1, 5])
    func makeUpsRejectUnsupportedLaneCounts(laneCount: Int) {
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try makeUps(runs: [], laneCount: laneCount)
        }
    }

    @Test func twoLaneTrackMakesUpOnlyTwoLanes() throws {
        let heats = try makeUps(runs: [], laneCount: 2)
        #expect(shape(heats) == [[carA, nil], [nil, carA]])
    }

    @Test func groupKeyFollowsClassGroupingAndLevel() {
        #expect(Corrections.groupKey(for: entry(.open, level: nil), grouping: .separate) == "open")
        #expect(Corrections.groupKey(for: entry(.open, level: 2), grouping: .mixed) == "open")
        #expect(Corrections.groupKey(for: entry(.official, level: 2), grouping: .mixed) == "official")
        #expect(Corrections.groupKey(for: entry(.official, level: 2), grouping: .separate) == "level-2")
        #expect(Corrections.groupKey(for: entry(.official, level: nil), grouping: .separate) == nil)
        #expect(Corrections.groupKey(for: entry(.official, level: nil), grouping: .mixed) == "official")
    }

    @Test func reinstateRefillsLanesOnlyInHeatsThatHaveNotStartedAndMakesUpTheRest() throws {
        let queued = Heat(id: 5, sequence: 5, status: .queued)
        let staged = Heat(id: 6, sequence: 6, status: .staged)
        let running = Heat(id: 7, sequence: 7, status: .running)
        let voided = Heat(id: 8, sequence: 8, status: .voided)
        let lineups = [
            HeatLineup(heat: queued, groupKey: "g", lanes: [nil, carA, nil, nil]),
            HeatLineup(heat: staged, groupKey: "g", lanes: [nil, nil, carA, nil]),
            HeatLineup(heat: running, groupKey: "g", lanes: [nil, nil, nil, carA]),
            HeatLineup(heat: voided, groupKey: "g", lanes: [carA, nil, nil, nil]),
        ]
        let plan = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: [], lineups: lineups, firstSequence: 30)
        #expect(plan.refilledLanes == [LaneRef(heatID: 5, lane: 2), LaneRef(heatID: 6, lane: 3)])
        #expect(shape(plan.makeUps) == [[carA, nil, nil, nil], [nil, nil, nil, carA]])
        #expect(plan.makeUps.map(\.sequence) == [30, 31])
    }

    @Test func reinstateWithAllLanesCountedOrCoveredNeedsNoMakeUps() throws {
        let queued = Heat(id: 5, sequence: 5, status: .queued)
        let lineups = [HeatLineup(heat: queued, groupKey: "g", lanes: [nil, nil, nil, carA])]
        let runs = (1...3).map { acceptedRun(lane: $0, entry: carA) }
        let plan = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: runs,
            lineups: lineups + [HeatLineup(heat: done, groupKey: "g", lanes: [carA])], firstSequence: 30)
        #expect(plan.makeUps.isEmpty)
        #expect(plan.refilledLanes == [LaneRef(heatID: 5, lane: 4)])
    }

    @Test func makeUpsOnAThreeLaneTrackCoverThreeLanes() throws {
        let heats = try Corrections.makeUps(
            for: carA, groupKey: "open", laneCount: 3, runs: [], lineups: [], firstSequence: 1)
        #expect(shape(heats) == [[carA, nil, nil], [nil, carA, nil], [nil, nil, carA]])
    }

    @Test func entirelyEmptyLineupsCoverNothing() throws {
        let empty = [
            HeatLineup(heat: Heat(id: 5, sequence: 5, status: .queued), groupKey: "g", lanes: []),
            HeatLineup(
                heat: Heat(id: 6, sequence: 6, status: .staged), groupKey: "g",
                lanes: [nil, nil, nil, nil]),
        ]
        let heats = try Corrections.makeUps(
            for: carA, groupKey: "g", laneCount: 4, runs: [], lineups: empty, firstSequence: 1)
        #expect(heats.count == 4)
        let plan = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: [], lineups: empty, firstSequence: 1)
        #expect(plan.refilledLanes.isEmpty)
        #expect(plan.makeUps.count == 4)
    }

    @Test func armedHeatCoversALaneForMakeUpsButNotForReinstate() throws {
        let armed = [
            HeatLineup(
                heat: Heat(id: 5, sequence: 5, status: .armed), groupKey: "g",
                lanes: [nil, carA, nil, nil])
        ]
        let makeUps = try Corrections.makeUps(
            for: carA, groupKey: "g", laneCount: 4, runs: [], lineups: armed, firstSequence: 1)
        #expect(shape(makeUps) == [[carA, nil, nil, nil], [nil, nil, carA, nil], [nil, nil, nil, carA]])
        let plan = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: [], lineups: armed, firstSequence: 1)
        #expect(plan.refilledLanes.isEmpty)
        #expect(plan.makeUps.count == 4)
    }

    @Test func reinstateIgnoresCarsInDoneHeatsWithoutRuns() throws {
        let doneLineup = HeatLineup(heat: done, groupKey: "g", lanes: [carA, nil, nil, nil])
        let plan = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: [], lineups: [doneLineup], firstSequence: 1)
        #expect(plan.refilledLanes.isEmpty)
        #expect(plan.makeUps.count == 4)
    }

    @Test func makeUpsAndReinstateDoNotDependOnInputOrder() throws {
        let queued = HeatLineup(
            heat: Heat(id: 5, sequence: 5, status: .queued), groupKey: "g",
            lanes: [nil, carA, nil, nil])
        let staged = HeatLineup(
            heat: Heat(id: 6, sequence: 6, status: .staged), groupKey: "g",
            lanes: [nil, nil, carA, carA])
        let finished = HeatLineup(heat: done, groupKey: "g", lanes: [carA])
        let runs = [
            acceptedRun(lane: 1, entry: carA, at: 1), acceptedRun(attempt: 2, lane: 1, entry: carA, at: 2),
            acceptedRun(lane: 2, entry: carB),
        ]
        let lineups = [queued, staged, finished]
        let forwardMakeUps = try Corrections.makeUps(
            for: carA, groupKey: "g", laneCount: 4, runs: runs, lineups: lineups, firstSequence: 1)
        let reversedMakeUps = try Corrections.makeUps(
            for: carA, groupKey: "g", laneCount: 4, runs: runs.reversed(),
            lineups: lineups.reversed(), firstSequence: 1)
        #expect(forwardMakeUps == reversedMakeUps)
        let forward = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: runs, lineups: lineups, firstSequence: 1)
        let reversed = try Corrections.reinstate(
            carA, groupKey: "g", laneCount: 4, runs: runs.reversed(), lineups: lineups.reversed(),
            firstSequence: 1)
        #expect(forward == reversed)
        #expect(
            forward.refilledLanes == [
                LaneRef(heatID: 5, lane: 2), LaneRef(heatID: 6, lane: 3), LaneRef(heatID: 6, lane: 4),
            ])
    }
}

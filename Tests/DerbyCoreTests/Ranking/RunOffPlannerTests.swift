import Testing

@testable import DerbyCore

private func ids(_ n: Int) -> [EntryID] { (1...n).map { EntryID(Int64($0)) } }

private func slot(_ lane: Int, _ entry: Int64) -> RunOffLaneSlot {
    RunOffLaneSlot(lane: lane, entry: EntryID(entry))
}

@Test(arguments: 2...4)
func drawFitsAllCarsInOneHeatWhenLanesSuffice(count: Int) throws {
    let plan = try RunOffPlanner.draw(tied: ids(count), laneCount: 4, seed: 7)
    #expect(plan.method == .randomDraw)
    #expect(plan.heats.count == 1)
    #expect(Set(plan.heats[0].slots.map(\.entry)) == Set(ids(count)))
    let lanes = plan.heats[0].slots.map(\.lane)
    #expect(Set(lanes).count == count)
    #expect(lanes.allSatisfy { (1...4).contains($0) })
    #expect(lanes == lanes.sorted())
}

@Test(arguments: [(5, 4, [3, 2]), (8, 4, [4, 4]), (9, 4, [3, 3, 3]), (3, 2, [2, 1]), (7, 3, [3, 2, 2])])
func drawSpreadsCarsEvenlyOverSeveralHeats(count: Int, lanes: Int, sizes: [Int]) throws {
    let plan = try RunOffPlanner.draw(tied: ids(count), laneCount: lanes, seed: 3)
    #expect(plan.heats.map { $0.slots.count } == sizes)
    #expect(Set(plan.heats.flatMap { $0.slots.map(\.entry) }) == Set(ids(count)))
    #expect(plan.heats.flatMap { $0.slots.map(\.entry) }.count == count)
    for heat in plan.heats {
        #expect(Set(heat.slots.map(\.lane)).count == heat.slots.count)
        #expect(heat.slots.allSatisfy { (1...lanes).contains($0.lane) })
    }
}

@Test func drawIsDeterministicForASeedAndIndependentOfInputOrder() throws {
    let p1 = try RunOffPlanner.draw(tied: ids(6), laneCount: 4, seed: 42)
    let p2 = try RunOffPlanner.draw(tied: ids(6).reversed(), laneCount: 4, seed: 42)
    #expect(p1 == p2)
}

@Test func drawVariesAcrossSeeds() throws {
    var plans = Set<RunOffPlan>()
    for seed in 0..<20 {
        plans.insert(try RunOffPlanner.draw(tied: ids(4), laneCount: 4, seed: UInt64(seed)))
    }
    #expect(plans.count > 1)
}

@Test func planRecordsTheTiedCars() throws {
    let plan = try RunOffPlanner.draw(tied: ids(3), laneCount: 4, seed: 1)
    #expect(plan.tied == Set(ids(3)))
    let round = plan.round(heatIDs: [5])
    #expect(round == RunOffRound(tied: Set(ids(3)), heatIDs: [5]))
}

@Test func drawRejectsFewerThanTwoCars() {
    #expect(throws: RunOffPlanError.needsAtLeastTwoCars) {
        try RunOffPlanner.draw(tied: ids(1), laneCount: 4, seed: 1)
    }
    #expect(throws: RunOffPlanError.needsAtLeastTwoCars) {
        try RunOffPlanner.draw(tied: [], laneCount: 4, seed: 1)
    }
}

@Test func drawRejectsDuplicateCarsAndBadLaneCounts() {
    #expect(throws: RunOffPlanError.duplicateCar(EntryID(1))) {
        try RunOffPlanner.draw(tied: [EntryID(1), EntryID(1)], laneCount: 4, seed: 1)
    }
    #expect(throws: RunOffPlanError.invalidLaneCount) {
        try RunOffPlanner.draw(tied: ids(2), laneCount: 0, seed: 1)
    }
}

@Test func judgeChoiceKeepsTheJudgesLanes() throws {
    let plan = try RunOffPlanner.judgeChoice(
        tied: ids(3), laneCount: 4, heats: [[slot(4, 1), slot(2, 3), slot(1, 2)]])
    #expect(plan.method == .judgeChoice)
    #expect(plan.heats.count == 1)
    #expect(plan.heats[0].slots == [slot(1, 2), slot(2, 3), slot(4, 1)])
}

@Test func judgeChoiceSplitsHeatsOnlyWhenMoreCarsTieThanLanes() throws {
    let plan = try RunOffPlanner.judgeChoice(
        tied: ids(5), laneCount: 4,
        heats: [[slot(1, 1), slot(2, 2), slot(3, 3), slot(4, 4)], [slot(2, 5)]])
    #expect(plan.heats.count == 2)
    #expect(throws: RunOffPlanError.unnecessaryHeatSplit) {
        try RunOffPlanner.judgeChoice(
            tied: ids(3), laneCount: 4, heats: [[slot(1, 1), slot(2, 2)], [slot(1, 3)]])
    }
    #expect(throws: RunOffPlanError.unnecessaryHeatSplit) {
        try RunOffPlanner.judgeChoice(
            tied: ids(5), laneCount: 4,
            heats: [[slot(1, 1), slot(2, 2)], [slot(1, 3), slot(2, 4)], [slot(1, 5)]])
    }
}

@Test func judgeChoiceRejectsEachIllegalAssignment() {
    func choose(_ heats: [[RunOffLaneSlot]], lanes: Int = 4) throws -> RunOffPlan {
        try RunOffPlanner.judgeChoice(tied: ids(3), laneCount: lanes, heats: heats)
    }
    #expect(throws: RunOffPlanError.laneUsedTwice(heat: 0, lane: 1)) {
        try choose([[slot(1, 1), slot(1, 2), slot(2, 3)]])
    }
    #expect(throws: RunOffPlanError.laneOutOfRange(5)) {
        try choose([[slot(5, 1), slot(2, 2), slot(3, 3)]])
    }
    #expect(throws: RunOffPlanError.laneOutOfRange(0)) {
        try choose([[slot(0, 1), slot(2, 2), slot(3, 3)]])
    }
    #expect(throws: RunOffPlanError.duplicateCar(EntryID(1))) {
        try choose([[slot(1, 1), slot(2, 1), slot(3, 2), slot(4, 3)]])
    }
    #expect(throws: RunOffPlanError.carsDoNotMatchTie) {
        try choose([[slot(1, 1), slot(2, 2)]])
    }
    #expect(throws: RunOffPlanError.carsDoNotMatchTie) {
        try choose([[slot(1, 1), slot(2, 2), slot(3, 3), slot(4, 9)]])
    }
    #expect(throws: RunOffPlanError.emptyHeat) {
        try choose([[slot(1, 1), slot(2, 2), slot(3, 3)], []])
    }
}

@Test func drawFromASeedIsReproducibleAndVaries() throws {
    let first = try RunOffPlanner.draw(tied: ids(6), laneCount: 4, seed: 99)
    #expect(first == (try RunOffPlanner.draw(tied: ids(6).reversed(), laneCount: 4, seed: 99)))
    let others = try (0..<20).map { try RunOffPlanner.draw(tied: ids(4), laneCount: 4, seed: UInt64($0)) }
    #expect(Set(others).count > 1)
    #expect(first.method == .randomDraw)
}

@Test(arguments: [
    (3, 4, UInt64(42), [[(1, 1), (2, 3), (4, 2)]]),
    (5, 2, UInt64(7), [[(1, 5), (2, 2)], [(1, 4), (2, 1)], [(2, 3)]]),
    (4, 4, UInt64(0), [[(1, 3), (2, 2), (3, 1), (4, 4)]]),
])
func drawMatchesPinnedLineupsSoAStoredSeedReproducesIt(
    count: Int, lanes: Int, seed: UInt64, expected: [[(Int, Int64)]]
) throws {
    let plan = try RunOffPlanner.draw(tied: ids(count), laneCount: lanes, seed: seed)
    let actual = plan.heats.map { $0.slots.map { ($0.lane, $0.entry.rawValue) } }
    #expect(actual.map { $0.map { [$0.0, Int($0.1)] } } == expected.map { $0.map { [$0.0, Int($0.1)] } })
}

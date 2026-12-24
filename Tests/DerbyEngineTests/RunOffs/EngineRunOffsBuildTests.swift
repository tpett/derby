import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRunOffsBuildTests {
    private func settle(_ h: EngineHarness, lanes: Int = 4) throws {
        try h.setLaneCount(lanes)
        try h.engine.updateSettings {
            $0.championEnabled = false
            $0.grouping = .separate
        }
    }

    @Test func aDrawBuildsOneRunOffHeatThatIsTheLoggedPlan() async throws {
        try await withEngine { h in
            try settle(h)
            let cars = try h.seedRaced(cars: 3)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 42))

            let plan = try RunOffPlanner.draw(tied: cars, laneCount: 4, seed: 42)
            #expect(build.seed == 42 && build.method == .randomDraw)
            #expect(build.heats == plan.heats)
            let heat = try #require(try h.runOffHeats().first)
            #expect(try h.runOffHeats().count == 1 && build.heatIDs == [Int(heat.id)])
            #expect(heat.kind == .oneOff && !heat.counts && heat.status == .queued)
            #expect(heat.group == "level-1")
            var expected = [Int64?](repeating: nil, count: 4)
            for slot in plan.heats[0].slots { expected[slot.lane - 1] = slot.entry.rawValue }
            #expect(heat.lanes == expected)
        }
    }

    @Test func theSameSeedDrawsTheSameLanesOnAnotherEvent() async throws {
        var drawn: [[[Int64?]]] = []
        for _ in 0..<2 {
            try await withEngine { h in
                try settle(h)
                try h.seedRaced(cars: 4)
                try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 7))
                drawn.append(try h.runOffHeats().map(\.lanes))
            }
        }
        #expect(drawn[0] == drawn[1])
    }

    @Test func theDrawIsPersistedAndAuditedWithItsSeed() async throws {
        try await withEngine { h in
            try settle(h)
            let cars = try h.seedRaced(cars: 3)
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: .max))
            let stored = try #require(try h.storedRounds().first)
            #expect(stored.record.id == build.roundID)
            #expect(stored.record.method == .randomDraw && stored.record.seed == .max)
            #expect(stored.entries == cars && stored.heatIDs == build.heatIDs)

            let rows = try h.auditRows().filter { $0.command == "build-run-off" }
            #expect(Set(rows.map(\.groupID)).count == 1)
            let roundRow = try #require(rows.first { $0.entity == "run_off_round" })
            #expect(roundRow.reason == "Random lane draw, seed \(UInt64.max)")
            #expect(rows.filter { $0.entity == "heat" }.count == 1)
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 3)
            #expect(rows.filter { $0.entity == "run_off_round_entry" }.map(\.new) == cars.map { String($0.rawValue) })
        }
    }

    @Test func withoutASeedTheEngineDrawsOneAndReportsIt() async throws {
        try await withEngine { h in
            try settle(h)
            try h.seedRaced(cars: 2)
            let build = try h.engine.buildRunOff(for: try h.onlyTie())
            let seed = try #require(build.seed)
            #expect(try h.storedRounds().first?.record.seed == seed)
            #expect(
                try h.auditRows().first { $0.entity == "run_off_round" }?.reason
                    == "Random lane draw, seed \(seed)")
        }
    }

    @Test(arguments: [(2, 2), (2, 3), (3, 2), (3, 3), (3, 7), (4, 4), (4, 5), (4, 9), (2, 6)])
    func moreTiedCarsThanLanesSplitIntoHeatsWhereEveryCarRunsOnce(lanes: Int, count: Int)
        async throws
    {
        try await withEngine { h in
            try settle(h, lanes: lanes)
            let cars = try h.seedRaced(cars: count)
            try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 5))
            let heats = try h.runOffHeats()
            #expect(heats.count == (count + lanes - 1) / lanes)
            let placed = heats.flatMap { $0.lanes.compactMap { $0 } }
            #expect(placed.sorted() == cars.map(\.rawValue))
            #expect(heats.allSatisfy { $0.lanes.count == lanes && $0.status == .queued && !$0.counts })
            #expect(try h.storedRounds().first?.heatIDs == heats.map { Int($0.id) }.sorted())
        }
    }

    @Test func theRunOffHeatsGoInAsTheNextHeatsInOrder() async throws {
        try await withEngine { h in
            try settle(h, lanes: 2)
            try h.seedRaced(cars: 3)
            try h.queueMainHeat(sequence: 1000)
            try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            let heats = try h.storedHeats(laneCount: 2).filter { $0.status == .queued }
            #expect(heats.map(\.sequence) == [1000, 1001, 1002])
            #expect(heats.map(\.kind) == [.oneOff, .oneOff, .scheduled])
        }
    }

    @Test func theRaceJudgesChoiceIsKeptAsGiven() async throws {
        try await withEngine { h in
            try settle(h)
            let cars = try h.seedRaced(cars: 3)
            let choice = [runOffSlots([4: cars[0].rawValue, 1: cars[1].rawValue, 3: cars[2].rawValue])]
            let build = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .judgeChoice(choice))
            #expect(build.method == .judgeChoice && build.seed == nil)
            let heat = try #require(try h.runOffHeats().first)
            #expect(heat.lanes == [cars[1].rawValue, nil, cars[2].rawValue, cars[0].rawValue])
            let stored = try #require(try h.storedRounds().first)
            #expect(stored.record.method == .judgeChoice && stored.record.seed == nil)
            #expect(
                try h.auditRows().first { $0.entity == "run_off_round" }?.reason
                    == "Race Judge's lane choice")
        }
    }

    @Test func aTieOnTheOpenClassGetsAnOpenGroupHeat() async throws {
        try await withEngine { h in
            try settle(h)
            try h.seedRaced(cars: 2, level: nil, class: .open)
            try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 3))
            #expect(try h.runOffHeats().map(\.group) == ["open"])
        }
    }

    @Test func mixedGroupingPutsALevelTiesHeatInTheOfficialGroup() async throws {
        try await withEngine { h in
            try settle(h)
            try h.engine.updateSettings { $0.grouping = .mixed }
            try h.seedRaced(cars: 2, level: 2)
            try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 3))
            #expect(try h.runOffHeats().map(\.group) == ["official"])
        }
    }

    @Test func aFinalistCutTieIsRefusedBecauseItAffectsNoAward() async throws {
        try await withEngine { h in
            try h.engine.updateSettings {
                $0.awardsPerLevel = 1
                $0.finalistsPerLevel = 2
                $0.championEnabled = true
            }
            try h.seedRaced(cars: 1, timeUs: 3_000_000)
            let cars = try h.seedRaced(cars: 2, timeUs: 3_500_000)
            let cut = RunOffTie(group: .level(LevelID(1)), place: 2, entries: cars)
            #expect(throws: EngineError.runOffTieNotCurrent) {
                try h.engine.buildRunOff(for: cut, lanes: .randomDraw(seed: 3))
            }
        }
    }

    @Test func aTieThatIsNoLongerTheSameIsRefusedAndWritesNothing() async throws {
        try await withEngine { h in
            try settle(h)
            let cars = try h.seedRaced(cars: 3)
            let seen = try h.onlyTie()
            try h.engine.withdraw(cars[2])
            let before = try h.auditRows().count
            #expect(throws: EngineError.runOffTieNotCurrent) {
                try h.engine.buildRunOff(for: seen, lanes: .randomDraw(seed: 1))
            }
            #expect(try h.runOffHeats().isEmpty && h.storedRounds().isEmpty)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func aTieThatNeverNeededARunOffIsRefused() async throws {
        try await withEngine { h in
            try settle(h)
            try h.engine.updateSettings { $0.awardsPerLevel = 1 }
            try h.seedRaced(cars: 1, timeUs: 3_000_000)
            let cars = try h.seedRaced(cars: 2, timeUs: 3_500_000)
            let invented = RunOffTie(group: .level(LevelID(1)), place: 2, entries: cars)
            #expect(throws: EngineError.runOffTieNotCurrent) {
                try h.engine.buildRunOff(for: invented, lanes: .randomDraw(seed: 1))
            }
            #expect(try h.runOffHeats().isEmpty)
        }
    }

    @Test func aSecondRunOffForATieStillWaitingOnTheFirstIsRefused() async throws {
        try await withEngine { h in
            try settle(h)
            try h.seedRaced(cars: 2)
            let first = try h.engine.buildRunOff(for: try h.onlyTie(), lanes: .randomDraw(seed: 1))
            let open = try h.onlyTie()
            #expect(open.openRound?.heatIDs == Set(first.heatIDs))
            #expect(throws: EngineError.runOffAlreadyBuilt(heatIDs: first.heatIDs)) {
                try h.engine.buildRunOff(for: open, lanes: .randomDraw(seed: 2))
            }
            #expect(try h.storedRounds().count == 1 && h.runOffHeats().count == 1)
        }
    }

    @Test func aBadJudgeChoiceIsRefusedBeforeAnythingIsWritten() async throws {
        try await withEngine { h in
            try settle(h, lanes: 2)
            let cars = try h.seedRaced(cars: 3)
            let tie = try h.onlyTie()
            let before = try h.auditRows().count
            let cases: [([[RunOffLaneSlot]], RunOffPlanError)] = [
                ([runOffSlots([1: cars[0].rawValue, 2: cars[1].rawValue])], .carsDoNotMatchTie),
                (
                    [runOffSlots([1: cars[0].rawValue, 3: cars[1].rawValue]), runOffSlots([1: cars[2].rawValue])],
                    .laneOutOfRange(3)
                ),
                ([runOffSlots([1: cars[0].rawValue, 2: cars[1].rawValue, 3: cars[2].rawValue])], .laneOutOfRange(3)),
                (
                    [runOffSlots([1: cars[0].rawValue, 2: cars[1].rawValue]), runOffSlots([1: cars[1].rawValue])],
                    .duplicateCar(cars[1])
                ),
            ]
            for (choice, error) in cases {
                #expect(throws: EngineError.runOffPlanRefused(error)) {
                    try h.engine.buildRunOff(for: tie, lanes: .judgeChoice(choice))
                }
            }
            #expect(try h.runOffHeats().isEmpty && h.storedRounds().isEmpty)
            #expect(try h.auditRows().count == before)
        }
    }
}

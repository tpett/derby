import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlTiesTests: XCTestCase {
    private func raceAllEven(_ m: RaceControlModel, heats: Int = 4) async {
        for _ in 0..<heats { await m.stageAndAccept(["3.0", "3.0", "3.0", "3.0"]) }
    }

    func testNoTieIsListedBeforeAnyRaceIsRun() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertTrue(m.ties.isEmpty)
        }
    }

    func testATieForAnAwardPlaceIsListedWithItsCarsAndAnEnabledBuildButton() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            let tie = try XCTUnwrap(m.ties.first)
            XCTAssertEqual(m.ties.count, 1)
            XCTAssertEqual(tie.title, f.engine.snapshot.levels.first { $0.id == LevelID(1) }?.name)
            XCTAssertEqual(tie.place, 1)
            XCTAssertEqual(tie.cars.count, 4)
            XCTAssertNil(tie.buildBlocker)
            XCTAssertNil(tie.progress)
        }
    }

    func testBuildingARunOffAddsAQueuedRunOffHeatAndDisablesTheButton() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            m.buildRunOff(try XCTUnwrap(m.ties.first))
            let heat = try XCTUnwrap(f.heats.first { $0.stage == .runoff })
            XCTAssertEqual(heat.status, .queued)
            XCTAssertEqual(m.next?.id, heat.id)
            XCTAssertEqual(m.stageLabel, "Stage run-off")
            let tie = try XCTUnwrap(m.ties.first)
            XCTAssertEqual(tie.buildBlocker, "A run-off for these cars is waiting to be raced.")
            XCTAssertEqual(tie.progress, "Run-off built. Stage it from Up next.")
            m.buildRunOff(tie)
            XCTAssertEqual(f.heats.filter { $0.stage == .runoff }.count, 1)
        }
    }

    func testTheRunOffHeatRacesAndSettlesTheTie() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            m.buildRunOff(try XCTUnwrap(m.ties.first))
            await m.stageAndAccept(["3.4", "3.1", "3.2", "3.3"])
            XCTAssertTrue(m.ties.isEmpty)
        }
    }

    func testATieThatChangedSinceItWasShownIsRefusedWithAMessage() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            let tie = try XCTUnwrap(m.ties.first)
            try f.engine.editRun(heat: f.heats[0].id, lane: 1, time: "2.5", outcome: .finished)
            m.buildRunOff(tie)
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertNil(f.heats.first { $0.stage == .runoff })
        }
    }

    func testAnOpenClassTieIsNamedForTheOpenClass() async throws {
        try await withSettingsFixture { f in
            for number in 1...4 { try f.readyCar(number, class: .open) }
            try f.engine.buildSchedule(seed: 1)
            let m = RaceControlModel(engine: f.engine)
            await raceAllEven(m)
            XCTAssertEqual(m.ties.first?.title, "Open class")
        }
    }
}

@MainActor
final class RaceControlJudgeLaneTests: XCTestCase {
    private func raceAllEven(_ m: RaceControlModel, _ f: SettingsFixture) async {
        for _ in 0..<f.heats.count { await m.stageAndAccept(["3.0", "3.0", "3.0", "3.0"]) }
    }

    private func tiedRow(_ f: SettingsFixture, cars: Int = 4) async throws
        -> (RaceControlModel, TieRow)
    {
        let m = try f.raceModel(cars: cars)
        await raceAllEven(m, f)
        return (m, try XCTUnwrap(m.ties.first))
    }

    private func choose(_ m: RaceControlModel, _ row: TieRow, lanes: [Int], heats: [Int]? = nil) {
        for (index, car) in row.tie.entries.enumerated() {
            m.setJudgeLane(row, car, lanes[index])
            if let heats { m.setJudgeHeat(row, car, heats[index]) }
        }
    }

    func testTheRaceJudgeCanPickEachTiedCarsLane() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            XCTAssertEqual(m.judgeHeatCount(row), 1)
            choose(m, row, lanes: [4, 3, 2, 1])
            XCTAssertNil(m.judgeLanesBlocker(row))
            m.buildRunOffWithJudgeLanes(row)
            let cars = row.tie.entries
            let heat = try XCTUnwrap(f.heats.first { $0.stage == .runoff })
            XCTAssertEqual(heat.lanes, [cars[3], cars[2], cars[1], cars[0]])
            XCTAssertEqual(m.message?.isError, false)
        }
    }

    func testACarWithoutALaneNamesTheCorrectionAndBuildsNothing() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            m.setJudgeLane(row, row.tie.entries[0], 1)
            XCTAssertEqual(m.judgeLanesBlocker(row), "Choose a lane for every tied car.")
            m.buildRunOffWithJudgeLanes(row)
            XCTAssertEqual(m.message?.text, "Choose a lane for every tied car.")
            XCTAssertNil(f.heats.first { $0.stage == .runoff })
        }
    }

    func testACarsLaneCanBeClearedAgain() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            choose(m, row, lanes: [1, 2, 3, 4])
            m.setJudgeLane(row, row.tie.entries[0], nil)
            XCTAssertNotNil(m.judgeLanesBlocker(row))
        }
    }

    func testTwoCarsInOneLaneNameBothCarsTheLaneAndTheHeat() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            choose(m, row, lanes: [1, 2, 2, 3])
            XCTAssertEqual(
                m.judgeLanesBlocker(row),
                "Cars \(row.cars[1]) and \(row.cars[2]) share lane 2 in heat 1.")
            m.buildRunOffWithJudgeLanes(row)
            XCTAssertNil(f.heats.first { $0.stage == .runoff })
        }
    }

    func testMoreTiedCarsThanLanesAreSplitIntoHeatsByTheRaceJudge() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f, cars: 6)
            let cars = row.tie.entries
            XCTAssertEqual(cars.count, 6)
            XCTAssertEqual(m.judgeHeatCount(row), 2)
            choose(m, row, lanes: [1, 2, 3, 1, 2, 3], heats: [1, 1, 1, 2, 2, 2])
            XCTAssertNil(m.judgeLanesBlocker(row))
            m.buildRunOffWithJudgeLanes(row)
            let heats = f.heats.filter { $0.stage == .runoff }
            XCTAssertEqual(heats.count, 2)
            XCTAssertEqual(Set(heats.flatMap(\.lanes).compactMap { $0 }), Set(cars))
            XCTAssertEqual(heats[0].lanes.compactMap { $0 }, Array(cars[0..<3]))
        }
    }

    func testAMultiHeatChoiceNeedsEveryCarsHeatAndLaneAndEveryHeatUsed() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f, cars: 6)
            choose(m, row, lanes: [1, 2, 3, 4, 1, 2])
            XCTAssertEqual(
                m.judgeLanesBlocker(row), "Choose a heat and a lane for every tied car.")
            choose(m, row, lanes: [1, 2, 3, 4, 1, 2], heats: [1, 1, 1, 1, 1, 1])
            XCTAssertEqual(
                m.judgeLanesBlocker(row),
                "Cars \(row.cars[0]) and \(row.cars[4]) share lane 1 in heat 1.")
        }
    }

    func testPicksBelongToTheTieAndAreForgottenWhenItsCarsChange() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            choose(m, row, lanes: [1, 2, 3, 4])
            var smaller = row
            smaller.tie.entries.removeLast()
            XCTAssertEqual(m.judgeSlot(smaller, smaller.tie.entries[0]), JudgeSlot())
            XCTAssertEqual(m.judgeSlot(row, row.tie.entries[0]).lane, 1)
        }
    }

    func testASecondRoundForTheSameCarsStartsWithNoPicks() async throws {
        try await withSettingsFixture { f in
            let (m, row) = try await tiedRow(f)
            choose(m, row, lanes: [1, 2, 3, 4])
            m.buildRunOffWithJudgeLanes(row)
            await m.stageAndAccept(["3.0", "3.0", "3.0", "3.0"])
            let again = try XCTUnwrap(m.ties.first)
            XCTAssertEqual(again.tie.entries, row.tie.entries)
            XCTAssertEqual(again.tie.racedRounds, 1)
            XCTAssertEqual(m.judgeSlot(again, again.tie.entries[0]), JudgeSlot())
            XCTAssertEqual(m.judgeLanesBlocker(again), "Choose a lane for every tied car.")
        }
    }
}

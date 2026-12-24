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
    private func raceAllEven(_ m: RaceControlModel) async {
        for _ in 0..<4 { await m.stageAndAccept(["3.0", "3.0", "3.0", "3.0"]) }
    }

    func testTheRaceJudgeCanPickEachTiedCarsLane() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            let row = try XCTUnwrap(m.ties.first)
            XCTAssertNil(m.judgeLanesBlocker(row))
            let cars = row.tie.entries
            let picks = Dictionary(uniqueKeysWithValues: zip(cars, [4, 3, 2, 1]))
            m.buildRunOff(row, judgeLanes: picks)
            let heat = try XCTUnwrap(f.heats.first { $0.stage == .runoff })
            XCTAssertEqual(heat.lanes, [cars[3], cars[2], cars[1], cars[0]])
            XCTAssertEqual(m.message?.isError, false)
        }
    }

    func testALaneChosenTwiceIsRefusedByTheEngineAndNothingIsBuilt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            let row = try XCTUnwrap(m.ties.first)
            let picks = Dictionary(uniqueKeysWithValues: zip(row.tie.entries, [1, 1, 2, 3]))
            m.buildRunOff(row, judgeLanes: picks)
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertNil(f.heats.first { $0.stage == .runoff })
        }
    }

    func testACarLeftWithoutALaneIsRefusedAndNothingIsBuilt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            let row = try XCTUnwrap(m.ties.first)
            let picks = Dictionary(uniqueKeysWithValues: zip(row.tie.entries.dropLast(), [1, 2, 3]))
            m.buildRunOff(row, judgeLanes: picks)
            XCTAssertEqual(
                m.message,
                RaceControlModel.Message(text: "Choose a lane for every tied car.", isError: true))
            XCTAssertNil(f.heats.first { $0.stage == .runoff })
        }
    }

    func testMoreTiedCarsThanLanesLeavesTheDrawAsTheOnlyChoice() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await raceAllEven(m)
            var row = try XCTUnwrap(m.ties.first)
            row.tie.entries.append(EntryID(900))
            XCTAssertEqual(
                m.judgeLanesBlocker(row),
                "More cars are tied than there are lanes. Use the random draw.")
        }
    }
}

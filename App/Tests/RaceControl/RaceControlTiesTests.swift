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

import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlStageTests: XCTestCase {
    func testTheNextHeatIsTheLowestQueuedOneAndTheButtonNamesIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertEqual(m.next?.id, f.heats[0].id)
            XCTAssertNil(m.current)
            XCTAssertEqual(m.stageLabel, "Stage heat 1")
            XCTAssertNil(m.stageBlocker)
            XCTAssertEqual(m.banner.kind, .stage)
        }
    }

    func testTheUpNextCardListsWhoRunsInEachLaneOfTheNextHeat() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let next = try XCTUnwrap(m.next)
            XCTAssertEqual(m.nextLanes.map(\.entry), next.lanes)
            XCTAssertEqual(m.nextLanes.map(\.lane), [1, 2, 3, 4])
        }
    }

    func testTheUpNextCardShowsEachLanesRacerAndCarNumberInThatLanesRow() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let size = CGSize(width: 520, height: 600)
            let rows = await HostedWindow.with(StageNextCard(model: m).frame(width: size.width), size: size) {
                AccessibilityTree.elements(in: $0.host).map(\.text)
            }
            for lane in m.nextLanes {
                guard case .car(let car) = lane.occupant else {
                    return XCTFail("lane \(lane.lane) is empty")
                }
                let row = try XCTUnwrap(rows.first { $0.contains(car.racer) }, "\(car.racer) missing from \(rows)")
                XCTAssertTrue(row.contains(car.number), "\(car.number) missing from \(row)")
                XCTAssertTrue(row.hasPrefix("\(lane.lane)"), "lane \(lane.lane) missing from \(row)")
            }
        }
    }

    func testNoNextHeatMeansNoUpNextLanes() async throws {
        try await withSettingsFixture { f in
            let m = RaceControlModel(engine: f.engine)
            XCTAssertTrue(m.nextLanes.isEmpty)
        }
    }

    func testStagingPlacesTheHeatAndTheNextOneMovesUp() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let first = f.heats[0].id
            await m.stageNext()
            XCTAssertEqual(f.heat(first)?.status, .staged)
            XCTAssertEqual(m.current?.id, first)
            XCTAssertEqual(m.next?.id, f.heats[1].id)
            XCTAssertEqual(m.banner.kind, .arm)
            XCTAssertNil(m.message)
        }
    }

    func testStagingIsBlockedUntilTheCurrentHeatIsAccepted() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            XCTAssertEqual(m.stageBlocker, "Accept or re-run heat 1 first.")
            await m.stageNext()
            XCTAssertEqual(f.heats.filter { $0.status == .staged }.count, 1)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testStagingWithoutAScheduleSaysToBuildOne() async throws {
        try await withSettingsFixture { f in
            let m = RaceControlModel(engine: f.engine)
            XCTAssertEqual(m.stageBlocker, "Build the schedule first.")
            XCTAssertEqual(m.banner.title, "Build the schedule to start racing")
        }
    }

    func testStageAndArmInOneStepNeedsAConnectedTimer() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try f.engine.updateSettings { $0.stageAndArm = true }
            XCTAssertEqual(m.stageLabel, "Stage heat 1")
            try await f.attachTimer()
            XCTAssertEqual(m.stageLabel, "Stage heat 1 & arm gate")
            await m.stageNext()
            XCTAssertEqual(m.current?.status, .armed)
        }
    }

    func testStageAndArmKeepsTheStagingWhenArmingFails() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try f.engine.updateSettings { $0.stageAndArm = true }
            try await f.engine.attachTimer(ArmFailingTimer(), scheduler: ManualScheduler())
            await m.stageNext()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testArmingNeedsATimerAndExplainsWhy() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            XCTAssertEqual(
                m.armBlocker, "Connect a timer to arm the gate. You can still type the times.")
            await m.arm()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testArmingMovesTheHeatToArmedAndDisarmingBringsItBack() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            XCTAssertNil(m.armBlocker)
            await m.arm()
            XCTAssertEqual(m.current?.status, .armed)
            let calls = await stub.calls
            XCTAssertEqual(Array(calls.suffix(2)), ["reset", "arm"])
            XCTAssertEqual(m.banner.kind, .waiting)
            XCTAssertNil(m.disarmBlocker)
            m.disarm()
            XCTAssertEqual(m.current?.status, .staged)
        }
    }

    func testArmingIsBlockedWhileASavedResultIsWaiting() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await m.stageNext()
            try f.seedPending(heat: m.current!.id, times: [1: 3_100_000])
            XCTAssertEqual(
                m.armBlocker, "Discard or accept the saved result before arming.")
        }
    }

    func testDisarmAndUnstageAreOnlyOfferedInTheirOwnState() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertNotNil(m.unstageBlocker)
            XCTAssertNotNil(m.disarmBlocker)
            await m.stageNext()
            XCTAssertNil(m.unstageBlocker)
            XCTAssertEqual(m.disarmBlocker, "Only an armed heat can be disarmed.")
            m.unstage()
            XCTAssertNil(m.current)
            XCTAssertEqual(f.heats[0].status, .queued)
        }
    }

    func testUnstagingAnArmedHeatIsBlocked() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            XCTAssertEqual(m.unstageBlocker, "Disarm the heat before unstaging it.")
        }
    }

    func testAHeatBuiltAfterTheLastScheduledOneIsStagedInSequence() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            for _ in 0..<4 { await m.stageAndAccept() }
            XCTAssertNil(m.next)
            XCTAssertEqual(m.banner.title, "No heat is waiting")
            let extra = try f.engine.addOneOffHeat(lanes: [f.entryID(number: 1), nil, nil, nil])
            XCTAssertEqual(m.next?.id, extra)
            XCTAssertEqual(m.stageLabel, "Stage extra heat")
        }
    }
}

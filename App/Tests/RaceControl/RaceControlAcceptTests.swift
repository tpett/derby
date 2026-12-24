import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlAcceptTests: XCTestCase {
    func testEveryLaneOfTheStagedHeatShowsItsCarForTwoThreeAndFourLanes() async throws {
        for count in 2...4 {
            try await withSettingsFixture { f in
                let m = try f.raceModel(cars: 4, laneCount: count)
                await m.stageNext()
                XCTAssertEqual(m.lanes.map(\.lane), Array(1...count))
                XCTAssertEqual(m.lanes.filter(\.isEditable).count, count)
                for lane in m.lanes {
                    guard case .car(let number, _) = lane.occupant else {
                        return XCTFail("lane \(lane.lane) empty")
                    }
                    XCTAssertTrue(number.hasPrefix("#"))
                }
            }
        }
    }

    func testLanesAreListedLowestFirstWhateverTheNowRacingOrderIs() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try f.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            await m.stageNext()
            XCTAssertEqual(m.lanes.map(\.lane), [1, 2, 3, 4])
        }
    }

    func testAnEmptyLaneAndAWithdrawnCarTakeNoTime() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel(cars: 5)
            let heat = f.heats[0]
            let leaving = try XCTUnwrap(heat.lanes[0])
            try f.engine.withdraw(leaving)
            await m.stageNext()
            XCTAssertEqual(m.lanes[0].occupant, .absent(reason: "Withdrawn"))
            XCTAssertFalse(m.lanes[0].isEditable)
            m.type(["", "3.2", "3.3", "3.4"])
            XCTAssertNil(m.acceptBlocker)
            m.accept()
            XCTAssertEqual(f.runs(heat: heat.id).map(\.lane), [2, 3, 4])
        }
    }

    func testTypedTimesRecomputePlacesAtOnce() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.4", "3.1", "3.2", "3.3"])
            XCTAssertEqual(m.lanes.map(\.place), [4, 1, 2, 3])
            m.setTime(lane: 1, "3.0")
            XCTAssertEqual(m.lanes.map(\.place), [1, 2, 3, 4])
            m.setOutcome(lane: 1, .dnf)
            m.setTime(lane: 1, "")
            XCTAssertEqual(m.lanes.map(\.place), [nil, 1, 2, 3])
        }
    }

    func testAcceptIsBlockedUntilEveryCarHasATimeOrAnUnfinishedOutcome() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            XCTAssertEqual(m.acceptBlocker, "Lane 1: enter a time or mark the car unfinished.")
            m.accept()
            XCTAssertEqual(m.current?.status, .staged)
            XCTAssertEqual(m.message?.isError, true)
            m.type(["3.1", "3.2", "3.3"])
            XCTAssertEqual(m.acceptBlocker, "Lane 4: enter a time or mark the car unfinished.")
            m.setOutcome(lane: 4, .disabled)
            XCTAssertNil(m.acceptBlocker)
        }
    }

    func testAcceptingRecordsTheTypedTimesAndClearsTheScreen() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let first = f.heats[0].id
            await m.stageAndAccept()
            XCTAssertEqual(f.heat(first)?.status, .done)
            XCTAssertEqual(
                f.runs(heat: first).map(\.timeUs), [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            XCTAssertTrue(f.runs(heat: first).allSatisfy { $0.isAccepted && $0.source == .manual })
            XCTAssertNil(m.current)
            XCTAssertEqual(m.message?.isError, false)
            XCTAssertEqual(m.banner.kind, .stage)
        }
    }

    func testTheNextHeatStartsWithBlankTimesNotTheLastOnes() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            await m.stageNext()
            XCTAssertEqual(m.lanes.map(\.time), ["", "", "", ""])
        }
    }

    func testTypedTimesAreAcceptedFromArmedAndRunningToo() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let stub = try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            m.type(["3.1", "3.2", "3.3", "3.4"])
            m.accept()
            XCTAssertEqual(f.heats[0].status, .done)
            await m.stageNext()
            await m.arm()
            await stub.emit(.gateOpened)
            await waitUntil { m.current?.status == .running }
            m.type(["3.1", "3.2", "3.3", "3.4"])
            m.accept()
            XCTAssertEqual(f.heats[1].status, .done)
        }
    }

    func testATimerResultShowsInTheLanesAndAcceptsAsTheTimersOwn() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try await f.attachTimer()
            await m.stageNext()
            await m.arm()
            let id = try XCTUnwrap(m.current).id
            try f.seedPending(
                heat: id, times: [1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])
            XCTAssertEqual(m.lanes.map(\.time), ["3.100", "3.200", "3.300", "3.400"])
            XCTAssertEqual(m.lanes.map(\.place), [1, 2, 3, 4])
            XCTAssertEqual(m.banner.kind, .review)
            XCTAssertNil(m.acceptBlocker)
            m.accept()
            XCTAssertEqual(f.runs(heat: id).map(\.source), [.timer, .timer, .timer, .timer])
            XCTAssertEqual(f.heat(id)?.status, .done)
        }
    }

    func testABlankLaneInATimerResultMustBeTypedThenTheWholeHeatIsAccepted() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            try f.seedPending(heat: id, times: [1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: nil])
            XCTAssertEqual(m.acceptBlocker, "Lane 4: enter a time or mark the car unfinished.")
            m.setOutcome(lane: 4, .dnf)
            XCTAssertNil(m.acceptBlocker)
            m.accept()
            XCTAssertEqual(f.runs(heat: id).map(\.outcome), [.finished, .finished, .finished, .dnf])
            XCTAssertEqual(f.heat(id)?.status, .done)
        }
    }

    func testEditingATimerResultAcceptsTheTypedValuesInPlaceOfIt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            let id = try XCTUnwrap(m.current).id
            try f.seedPending(
                heat: id, times: [1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])
            m.setTime(lane: 2, "3.05")
            XCTAssertEqual(m.lanes.map(\.place), [2, 1, 3, 4])
            m.accept()
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 2 }?.timeUs, 3_050_000)
            XCTAssertEqual(f.runs(heat: id).filter { !$0.isAccepted }.count, 0)
        }
    }

    func testAnUnnumberedCarIsNamedAndStillTakesATime() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(3)
            try f.readyUnnumberedCar()
            try f.engine.buildSchedule(seed: 1)
            let m = RaceControlModel(engine: f.engine)
            await m.stageNext()
            let labels = m.lanes.compactMap { lane -> String? in
                if case .car(let number, _) = lane.occupant { number } else { nil }
            }
            XCTAssertTrue(labels.contains("No number"))
            XCTAssertEqual(labels.count, 4)
        }
    }

    func testAcceptingWithNoHeatInPlayIsRefusedWithAMessage() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.1", "3.2", "3.3", "3.4"])
            try f.engine.unstage(heat: m.current!.id)
            m.accept()
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertTrue(f.runs(heat: f.heats[0].id).isEmpty)
        }
    }

    func testAnAcceptedHeatStartsTheDisplayEvent() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            let before = f.engine.displayEvent?.serial ?? 0
            await m.stageAndAccept()
            XCTAssertGreaterThan(f.engine.displayEvent?.serial ?? 0, before)
        }
    }
}

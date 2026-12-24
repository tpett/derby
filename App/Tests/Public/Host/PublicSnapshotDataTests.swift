import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class PublicSnapshotDataTests: XCTestCase {
    func testNowRacingShowsTheActiveHeat() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            XCTAssertEqual(PublicSnapshotData(f.engine.snapshot).nowRacingHeat?.sequence, 1)
            await r.model.stageNext()
            XCTAssertEqual(PublicSnapshotData(f.engine.snapshot).nowRacingHeat?.id, r.model.current?.id)
        }
    }

    func testNowRacingFallsBackToTheNextQueuedHeatWhenNothingIsActive() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageAndAccept()
            await r.model.stageAndAccept()
            XCTAssertEqual(PublicSnapshotData(f.engine.snapshot).nowRacingHeat?.sequence, 3)
            let done = f.engine.snapshot.schedule.heats.filter { $0.status == .done }.map(\.sequence)
            XCTAssertEqual(done.sorted(), [1, 2])
        }
    }

    func testNoScheduleMeansNoNowRacingHeat() async throws {
        try await withSettingsFixture { f in
            XCTAssertNil(PublicSnapshotData(f.engine.snapshot).nowRacingHeat)
        }
    }

    func testTheLatestAcceptedHeatIsTheLastOneAccepted() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            XCTAssertNil(PublicSnapshotData(f.engine.snapshot).latestAcceptedHeat)
            await r.model.stageAndAccept()
            let first = r.model.lastAccepted
            await r.model.stageAndAccept()
            XCTAssertNotEqual(PublicSnapshotData(f.engine.snapshot).latestAcceptedHeat, first)
            XCTAssertEqual(PublicSnapshotData(f.engine.snapshot).latestAcceptedHeat, r.model.lastAccepted)
        }
    }

    func testAPendingResultMarksTheHeatFinished() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageNext()
            let heat = r.model.current!.id
            XCTAssertFalse(PublicSnapshotData(f.engine.snapshot).hasTimerResult(heat: heat))
            try f.seedPending(heat: heat, times: [1: 3_000_000, 2: 3_100_000, 3: 3_200_000, 4: 3_300_000])
            XCTAssertTrue(PublicSnapshotData(f.engine.snapshot).hasTimerResult(heat: heat))
        }
    }

    func testStandingsProgressCountsOnlyTheHeatsOfTheShownGroup() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 4, levels: [1, 2], separate: true)
            await r.model.stageAndAccept()
            let data = PublicSnapshotData(f.engine.snapshot)
            let all = data.progress(for: .allLevels)
            XCTAssertEqual(all.complete, 1)
            XCTAssertGreaterThan(all.total, 1)
            let keys = Set(f.engine.snapshot.schedule.heats.map(\.groupKey))
            XCTAssertGreaterThan(keys.count, 1)
            let level1 = data.progress(for: .level(LevelID(1)))
            let level2 = data.progress(for: .level(LevelID(2)))
            XCTAssertEqual(level1.total + level2.total, all.total)
        }
    }
}

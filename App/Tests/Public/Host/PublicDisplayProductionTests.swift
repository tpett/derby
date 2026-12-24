import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class PublicDisplayProductionTests: XCTestCase {
    private func schedule(_ f: SettingsFixture) throws -> Int {
        try f.readyCars(4)
        try f.engine.updateSettings { $0.laneCount = 4 }
        try f.engine.buildSchedule(seed: 1)
        return f.heats[0].id
    }

    func testAnEventIsAppliedAfterTheCommandReturnsNotInsideIt() async throws {
        try await withSettingsFixture { f in
            let heat = try schedule(f)
            let controller = PublicDisplayController(engine: f.engine)
            defer { controller.stop() }
            _ = try await f.engine.stageHeat(heat)
            await waitUntil("the controller to show now racing") { controller.scene == .nowRacing }
            XCTAssertEqual(controller.scene, .nowRacing)
            try f.engine.unstage(heat: heat)
            XCTAssertEqual(controller.scene, .nowRacing)
            await waitUntil("the controller to return to welcome") { controller.scene == .welcome }
            XCTAssertEqual(controller.scene, .welcome)
        }
    }

    func testPersistingTheSceneDoesNotLoopThroughObservation() async throws {
        try await withSettingsFixture { f in
            let heat = try schedule(f)
            let controller = PublicDisplayController(engine: f.engine)
            defer { controller.stop() }
            let before = try f.auditCount()
            _ = try await f.engine.stageHeat(heat)
            await waitUntil("the scene to be persisted") { f.engine.snapshot.display.scene == "now_racing" }
            try f.engine.unstage(heat: heat)
            await waitUntil("the welcome scene to be persisted") { f.engine.snapshot.display.scene == "welcome" }
            try f.engine.updateSettings { $0.stageAndArm = true }
            await waitUntil("the controller to take the later settings change") {
                controller.snapshot.settings.stageAndArm
            }
            let groups = Set(
                try f.store.auditEntries().filter { $0.command == "set-display-scene" }.map(\.groupID))
            XCTAssertEqual(groups.count, 2)
            XCTAssertGreaterThan(try f.auditCount(), before)
        }
    }

    func testAnEventPublishedBeforeTheControllerStartedIsNotReplayedButTheNextOneIs() async throws {
        try await withSettingsFixture { f in
            let heat = try schedule(f)
            _ = try await f.engine.stageHeat(heat)
            let controller = PublicDisplayController(engine: f.engine)
            defer { controller.stop() }
            try f.engine.updateSettings { $0.stageAndArm = true }
            await waitUntil("the controller to take the settings change") { controller.snapshot.settings.stageAndArm }
            XCTAssertEqual(controller.scene, .welcome)
            try f.engine.unstage(heat: heat)
            _ = try await f.engine.stageHeat(heat)
            await waitUntil("the controller to show now racing") { controller.scene == .nowRacing }
            XCTAssertEqual(controller.scene, .nowRacing)
        }
    }

    func testAControllerForAFreshEngineTakesItsFirstEventDespiteAnotherEnginesHigherSerial() async throws {
        try await withSettingsFixture { first in
            let firstHeat = try schedule(first)
            let old = PublicDisplayController(engine: first.engine)
            defer { old.stop() }
            _ = try await first.engine.stageHeat(firstHeat)
            try first.engine.unstage(heat: firstHeat)
            _ = try await first.engine.stageHeat(firstHeat)
            XCTAssertGreaterThan(first.engine.displayEvent?.serial ?? 0, 1)
            try await withSettingsFixture { second in
                let heat = try schedule(second)
                let fresh = PublicDisplayController(engine: second.engine)
                defer { fresh.stop() }
                _ = try await second.engine.stageHeat(heat)
                await waitUntil("the fresh controller to show now racing") { fresh.scene == .nowRacing }
                XCTAssertEqual(fresh.scene, .nowRacing)
            }
        }
    }

    func testAStoppedControllerIgnoresLaterEvents() async throws {
        try await withSettingsFixture { f in
            let heat = try schedule(f)
            let stopped = PublicDisplayController(engine: f.engine)
            stopped.stop()
            let witness = PublicDisplayController(engine: f.engine)
            defer { witness.stop() }
            _ = try await f.engine.stageHeat(heat)
            await waitUntil("the running controller to show now racing") { witness.scene == .nowRacing }
            XCTAssertEqual(stopped.scene, .welcome)
        }
    }

    func testClosingTheEventStopsAndDropsItsController() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "derby-display-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "Event.derby")
        let store = try EventStore.create(at: folder)
        try store.close()
        let other = root.appending(path: "Other.derby")
        try EventStore.create(at: other).close()
        let session = EventSession(
            recents: RecentEvents(storage: PublicDisplayProductionTests.NoRecents()), home: root)
        try session.open(folder)
        let first = try XCTUnwrap(session.display)
        XCTAssertTrue(first.isRunning)
        try session.open(other)
        XCTAssertFalse(first.isRunning)
        XCTAssertFalse(first === session.display)
        let second = try XCTUnwrap(session.display)
        session.close()
        XCTAssertNil(session.display)
        XCTAssertFalse(second.isRunning)
        await session.waitForRetirement()
    }

    private final class NoRecents: RecentEventsStoring, @unchecked Sendable {
        func load() -> [String] { [] }
        func save(_ paths: [String]) {}
    }
}

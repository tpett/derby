import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class PublicDisplayControllerTests: XCTestCase {
    func testStagingShowsNowRacingAndUnstagingGoesBack() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            XCTAssertEqual(r.controller.scene, .welcome)
            await r.model.stageNext()
            r.deliver()
            XCTAssertEqual(r.controller.scene, .nowRacing)
            try r.engine.unstage(heat: r.model.current!.id)
            r.deliver()
            XCTAssertEqual(r.controller.scene, .welcome)
        }
    }

    func testEverySceneChangeIsPersistedOnceWithItsHoldFlag() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageNext()
            r.deliver()
            r.deliver()
            _ = r.controller.pick(.upNext)
            XCTAssertEqual(r.log.writes.map(\.scene), [.nowRacing, .upNext])
            XCTAssertEqual(r.log.writes.map(\.hold), [false, true])
        }
    }

    func testANoticeThatWasAlreadySeenIsNotApplied() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageNext()
            r.deliver()
            _ = r.controller.pick(.upNext)
            r.deliver()
            XCTAssertEqual(r.controller.scene, .upNext)
        }
    }

    func testAnEventPublishedBeforeTheControllerExistedIsNotReplayed() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageNext()
            let late = PublicDisplayController(
                snapshot: f.engine.snapshot, seenSerial: f.engine.displayEvent?.serial ?? 0,
                clock: { r.clock.now }, persist: { _, _ in })
            late.receive(snapshot: f.engine.snapshot, notice: f.engine.displayEvent)
            XCTAssertEqual(late.scene, .welcome)
        }
    }

    func testEventsThatArriveTogetherCollapseToTheNewestOne() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageAndAccept()
            await r.model.stageNext()
            let serial = f.engine.displayEvent?.serial ?? 0
            r.deliver()
            XCTAssertGreaterThan(serial, 2)
            XCTAssertEqual(r.controller.scene, .nowRacing)
            XCTAssertEqual(r.log.writes.map(\.scene), [.nowRacing])
        }
    }

    func testAcceptingShowsTheResultThenStandingsThenUpNext() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.model.stageAndAccept()
            r.deliver()
            XCTAssertEqual(r.controller.scene, .heatResult)
            XCTAssertEqual(r.controller.resultHeat, r.model.lastAccepted)
            r.clock.advance(seconds: f.engine.snapshot.settings.resultSeconds)
            r.controller.tick()
            guard case .standings = r.controller.scene else { return XCTFail("\(r.controller.scene)") }
            r.clock.advance(seconds: f.engine.snapshot.settings.standingsSeconds)
            r.controller.tick()
            XCTAssertEqual(r.controller.scene, .upNext)
            XCTAssertEqual(r.log.writes.count, 3)
        }
    }

    func testAcceptingChangesNothingWhenAutoShowIsOff() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            try f.engine.updateSettings { $0.autoShowResult = false }
            await r.model.stageNext()
            r.deliver()
            r.model.type(["3.1", "3.2", "3.3", "3.4"])
            r.model.accept()
            r.deliver()
            XCTAssertEqual(r.controller.scene, .nowRacing)
        }
    }

    func testAPickedSceneStaysUntilTheNextHeatIsStaged() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            XCTAssertEqual(r.controller.pick(.upNext), .shown)
            XCTAssertTrue(r.controller.sequencer.manualHold)
            r.clock.advance(seconds: 3600)
            r.controller.tick()
            XCTAssertEqual(r.controller.scene, .upNext)
            await r.model.stageNext()
            r.deliver()
            XCTAssertEqual(r.controller.scene, .nowRacing)
        }
    }

    func testTheRestoredSceneComesFromTheStoredDisplayState() async throws {
        try await withSettingsFixture { f in
            try f.engine.setDisplayScene(.upNext, manualHold: true)
            let r = try ControllerRig(f)
            XCTAssertEqual(r.controller.scene, .upNext)
            XCTAssertTrue(r.controller.sequencer.manualHold)
            r.clock.advance(seconds: 3600)
            r.controller.tick()
            XCTAssertEqual(r.controller.scene, .upNext)
        }
    }

    func testPickingAPodiumWithAnUnresolvedTieAsksFirst() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: true)
            r.deliver()
            let before = r.controller.scene
            let outcome = r.controller.pick(.podium(.level(LevelID(1))))
            guard case .needsConfirmation(let message) = outcome else { return XCTFail("\(outcome)") }
            XCTAssertTrue(message.contains("Unresolved tie for 1st place between 4 cars"), message)
            XCTAssertEqual(r.controller.scene, before)
            XCTAssertEqual(r.controller.pendingPick?.message, message)
            r.controller.confirmPendingPick()
            XCTAssertEqual(r.controller.scene, .podium(.level(LevelID(1))))
            XCTAssertNil(r.controller.pendingPick)
        }
    }

    func testCancellingAPendingPickLeavesTheSceneAlone() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: true)
            r.deliver()
            let before = r.controller.scene
            _ = r.controller.pick(.podium(.level(LevelID(1))))
            r.controller.cancelPendingPick()
            XCTAssertNil(r.controller.pendingPick)
            XCTAssertEqual(r.controller.scene, before)
        }
    }

    func testAPodiumWithoutATieShowsAtOnceAndRevealsLastPlaceFirst() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: false)
            r.deliver()
            XCTAssertEqual(r.controller.pick(.podium(.level(LevelID(1)))), .shown)
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [])
            XCTAssertTrue(r.controller.handle(.space))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [3])
            XCTAssertTrue(r.controller.handle(.rightArrow))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [2, 3])
            XCTAssertTrue(r.controller.handle(.downArrow))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [1, 2, 3])
            XCTAssertTrue(r.controller.handle(.space))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [1, 2, 3])
            XCTAssertTrue(r.controller.handle(.leftArrow))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [])
        }
    }

    func testARevealSurvivesAnUnrelatedSnapshotChange() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: false)
            r.deliver()
            _ = r.controller.pick(.podium(.level(LevelID(1))))
            _ = r.controller.handle(.space)
            try f.engine.updateSettings { $0.standingsTopN = 5 }
            r.deliver()
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [3])
        }
    }

    func testKeysDoNothingOnScenesThatTakeNoKeys() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            XCTAssertFalse(r.controller.handle(.space))
            XCTAssertEqual(r.controller.scene, .welcome)
        }
    }

    func testDesignAwardKeysMoveBetweenDecidedGroupsAndTheSceneFollows() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 2, levels: [1, 2])
            _ = try f.judges(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
            try f.engine.recordWinner(key: creativeWoodL2, entry: f.entryID(number: 3))
            r.deliver()
            let first = DisplayScene.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood))
            let second = DisplayScene.designAwards(level: .only(LevelID(2)), bodyType: .only(.wood))
            guard case .needsConfirmation(let message) = r.controller.pick(first) else { return XCTFail() }
            XCTAssertTrue(message.contains("undecided"), message)
            r.controller.confirmPendingPick()
            XCTAssertEqual(r.controller.scene, first)
            XCTAssertTrue(r.controller.handle(.space))
            XCTAssertEqual(r.controller.scene, second)
            XCTAssertEqual(r.controller.pager?.current?.level, .only(LevelID(2)))
            XCTAssertTrue(r.controller.handle(.leftArrow))
            XCTAssertEqual(r.controller.scene, first)
            XCTAssertEqual(r.log.writes.last?.scene, first)
        }
    }

    func testTheEngineStoresWhatTheControllerPersists() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let engine = f.engine
            let wired = PublicDisplayController(
                snapshot: engine.snapshot, seenSerial: 0, clock: { r.clock.now },
                persist: { try? engine.setDisplayScene($0, manualHold: $1) })
            _ = wired.pick(.upNext)
            XCTAssertEqual(engine.snapshot.display.displayScene, .upNext)
            XCTAssertTrue(engine.snapshot.display.manualHold)
        }
    }

    func testPickingAnotherAwardsGroupRepositionsThePagerButARefreshKeepsIt() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 2, levels: [1, 2])
            _ = try f.judges(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
            try f.engine.recordWinner(key: creativeWoodL2, entry: f.entryID(number: 3))
            r.deliver()
            let first = DisplayScene.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood))
            let second = DisplayScene.designAwards(level: .only(LevelID(2)), bodyType: .only(.wood))
            _ = r.controller.pick(first)
            r.controller.confirmPendingPick()
            _ = r.controller.pick(second)
            r.controller.confirmPendingPick()
            XCTAssertEqual(r.controller.pager?.current?.level, .only(LevelID(2)))
            r.deliver()
            XCTAssertEqual(r.controller.pager?.current?.level, .only(LevelID(2)))
            _ = r.controller.pick(first)
            r.controller.confirmPendingPick()
            XCTAssertEqual(r.controller.pager?.current?.level, .only(LevelID(1)))
            XCTAssertEqual(r.controller.scene, first)
        }
    }

    func testRepickingAPodiumHidesItsPlacesAgain() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: false)
            r.deliver()
            _ = r.controller.pick(.podium(.level(LevelID(1))))
            _ = r.controller.handle(.space)
            _ = r.controller.pick(.podium(.level(LevelID(1))))
            XCTAssertEqual(r.controller.reveal?.visiblePlaces, [])
        }
    }

    func testAConfirmationIsRenewedWhenTheFactsChangedUnderIt() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 2)
            _ = try f.judges(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
            r.deliver()
            let scene = DisplayScene.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood))
            guard case .needsConfirmation(let before) = r.controller.pick(scene) else { return XCTFail() }
            try f.engine.recordWinner(key: patrioticWoodL1, entry: f.entryID(number: 2))
            r.deliver()
            guard case .renewed(let after) = r.controller.confirmPendingPick() else { return XCTFail() }
            XCTAssertNotEqual(before, after)
            XCTAssertEqual(r.controller.scene, .welcome)
            XCTAssertEqual(r.controller.pendingPick?.message, after)
            XCTAssertEqual(r.controller.confirmPendingPick(), .shown)
            XCTAssertEqual(r.controller.scene, scene)
        }
    }

    func testAnUnchangedConfirmationStaysValidAcrossASnapshotRefresh() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 2)
            _ = try f.judges(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
            r.deliver()
            let scene = DisplayScene.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood))
            _ = r.controller.pick(scene)
            try f.engine.updateSettings { $0.standingsTopN = 5 }
            r.deliver()
            XCTAssertEqual(r.controller.confirmPendingPick(), .shown)
        }
    }

    func testAnEventSupersedesAPendingPickEvenWhenTheFactsAreTheSame() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, cars: 2)
            _ = try f.judges(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
            r.deliver()
            _ = r.controller.pick(.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood)))
            await r.model.stageNext()
            r.deliver()
            XCTAssertNil(r.controller.pendingPick)
            XCTAssertEqual(r.controller.scene, .nowRacing)
        }
    }
}

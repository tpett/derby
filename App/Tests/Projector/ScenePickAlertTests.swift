import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class ScenePickAlertTests: XCTestCase {
    private let scene = DisplayScene.designAwards(level: .only(LevelID(1)), bodyType: .only(.wood))

    private func arranged(_ f: SettingsFixture) throws -> ControllerRig {
        let r = try ControllerRig(f, cars: 2)
        _ = try f.judges(1)
        try f.engine.recordWinner(key: creativeWoodL1, entry: f.entryID(number: 1))
        r.deliver()
        return r
    }

    func testAPendingPickIsPresentedWithItsMessage() async throws {
        try await withSettingsFixture { f in
            let r = try arranged(f)
            let alert = ScenePickAlert(display: r.controller)
            XCTAssertFalse(alert.isPresented)
            _ = r.controller.pick(scene)
            alert.sync()
            XCTAssertTrue(alert.isPresented)
            XCTAssertEqual(alert.message, r.controller.pendingPick?.message)
        }
    }

    func testShowAnywayDismissesAndShowsTheScene() async throws {
        try await withSettingsFixture { f in
            let r = try arranged(f)
            let alert = ScenePickAlert(display: r.controller)
            _ = r.controller.pick(scene)
            alert.sync()
            alert.confirm()
            XCTAssertFalse(alert.isPresented)
            alert.representIfPending()
            XCTAssertFalse(alert.isPresented)
            XCTAssertEqual(r.controller.scene, scene)
        }
    }

    func testARenewedConfirmationIsDismissedThenPresentedAgainWithTheNewMessage() async throws {
        try await withSettingsFixture { f in
            let r = try arranged(f)
            let alert = ScenePickAlert(display: r.controller)
            _ = r.controller.pick(scene)
            alert.sync()
            let before = alert.message
            try f.engine.recordWinner(key: patrioticWoodL1, entry: f.entryID(number: 2))
            r.deliver()
            alert.confirm()
            XCTAssertFalse(alert.isPresented)
            XCTAssertEqual(r.controller.scene, .welcome)
            alert.representIfPending()
            XCTAssertTrue(alert.isPresented)
            XCTAssertNotEqual(alert.message, before)
        }
    }

    func testCancelDismissesForGood() async throws {
        try await withSettingsFixture { f in
            let r = try arranged(f)
            let alert = ScenePickAlert(display: r.controller)
            _ = r.controller.pick(scene)
            alert.sync()
            alert.cancel()
            alert.representIfPending()
            XCTAssertFalse(alert.isPresented)
            XCTAssertNil(r.controller.pendingPick)
        }
    }
}

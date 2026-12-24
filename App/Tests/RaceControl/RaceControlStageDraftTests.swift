import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlStageDraftTests: XCTestCase {
    func testTimesTypedWhileStageAndArmIsStillArmingAreKept() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try f.engine.updateSettings { $0.stageAndArm = true }
            let latch = Latch()
            try await f.attachTimer(StubTimer(resetLatch: latch))
            let staging = Task { await m.stageNext() }
            await latch.waitUntilEntered()
            XCTAssertEqual(m.current?.status, .staged)
            m.type(["3.1", "3.2", "3.3", "3.4"])
            await latch.release()
            await staging.value
            XCTAssertEqual(m.current?.status, .armed)
            XCTAssertEqual(m.lanes.map(\.time), ["3.1", "3.2", "3.3", "3.4"])
        }
    }

    func testStaleDraftsOfTheLastHeatAreGoneAsTheNextIsStaged() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.1", "3.2", "", ""])
            m.unstage()
            await m.stageNext()
            XCTAssertEqual(m.lanes.map(\.time), ["", "", "", ""])
        }
    }
}

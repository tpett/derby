import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class EngineTimerTimeoutTests: XCTestCase {
    func testItReadsTheEnginesStoredTimeout() async throws {
        try await withSettingsFixture { f in
            let setting = EngineTimerTimeout(engine: f.engine)
            XCTAssertEqual(setting.resultTimeoutSeconds, 30)
            try f.engine.updateTimerSettings { $0.resultTimeoutSeconds = 45 }
            XCTAssertEqual(setting.resultTimeoutSeconds, 45)
        }
    }

    func testItWritesTheTimeoutThroughTheEngineAndKeepsTheRest() async throws {
        try await withSettingsFixture { f in
            try f.engine.assignTimerSensor(3, toLane: 1)
            try f.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            try EngineTimerTimeout(engine: f.engine).setResultTimeoutSeconds(60)
            let stored = try f.engine.timerSettings()
            XCTAssertEqual(stored.resultTimeoutSeconds, 60)
            XCTAssertEqual(stored.laneMapping(laneCount: 4).sensors, [3, 2, 1, 4])
            XCTAssertTrue(stored.reverseLaneOrder)
        }
    }

    func testAnInvalidTimeoutIsRefusedAndStoresNothing() async throws {
        try await withSettingsFixture { f in
            let before = try f.auditCount()
            XCTAssertThrowsError(try EngineTimerTimeout(engine: f.engine).setResultTimeoutSeconds(0))
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testUnreadableStoredSettingsReadAsTheDefault() async throws {
        try await withSettingsFixture { f in
            try f.store.database.write { db in
                try db.execute(sql: "UPDATE settings SET timer_settings = 'not json'")
            }
            XCTAssertEqual(EngineTimerTimeout(engine: f.engine).resultTimeoutSeconds, 30)
        }
    }

    func testTheSettingsScreenModelSavesTheTimeoutIntoTheEngine() async throws {
        try await withSettingsFixture { f in
            let model = SettingsScreen.makeModel(engine: f.engine)
            XCTAssertEqual(model.resultTimeout, "30")
            model.resultTimeout = "75"
            model.commit(.resultTimeout)
            XCTAssertEqual(try f.engine.timerSettings().resultTimeoutSeconds, 75)
            XCTAssertEqual(model.status, .saved)
        }
    }

    func testAnInvalidTimeoutTypedInTheModelNeverReachesTheEngine() async throws {
        try await withSettingsFixture { f in
            let model = SettingsScreen.makeModel(engine: f.engine)
            model.resultTimeout = "0"
            model.commit(.resultTimeout)
            XCTAssertNotNil(model.errors[.resultTimeout])
            XCTAssertEqual(try f.engine.timerSettings().resultTimeoutSeconds, 30)
        }
    }
}

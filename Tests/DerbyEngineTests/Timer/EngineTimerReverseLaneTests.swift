import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerReverseLane")
struct EngineTimerReverseLaneTests {
    @Test func aFreshEventKeepsLaneOrder() async throws {
        try await withEngine { h in
            #expect(try h.engine.timerSettings().reverseLaneOrder == false)
            #expect(h.engine.snapshot.reverseLaneOrder == false)
        }
    }

    @Test func reversingPersistsAuditsAndPublishes() async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            #expect(try h.engine.timerSettings().reverseLaneOrder)
            #expect(h.engine.snapshot.reverseLaneOrder)
            let rows = try h.auditRows().dropFirst(before)
            #expect(rows.map(\.field) == ["timer_settings"])
        }
    }

    @Test func reversingKeepsTheMappingAndTimeout() async throws {
        try await withEngine { h in
            try h.engine.assignTimerSensor(3, toLane: 1)
            try h.engine.updateTimerSettings { $0.resultTimeoutSeconds = 45 }
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            let settings = try h.engine.timerSettings()
            #expect(settings.laneMapping(laneCount: 4).sensors == [3, 2, 1, 4])
            #expect(settings.resultTimeoutSeconds == 45)
        }
    }

    @Test func mappingAndTimeoutEditsKeepTheOrder() async throws {
        try await withEngine { h in
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            try h.engine.assignTimerSensor(3, toLane: 1)
            try h.engine.updateTimerSettings { $0.resultTimeoutSeconds = 45 }
            #expect(try h.engine.timerSettings().reverseLaneOrder)
            #expect(h.engine.snapshot.reverseLaneOrder)
        }
    }

    @Test func settingsStoredBeforeTheOptionExistedReadAsNotReversed() async throws {
        try await withEngine { h in
            try h.storeTimerSettings(#"{"sensors":[2,1,3,4],"resultTimeoutSeconds":40}"#)
            try h.engine.reload()
            #expect(try h.engine.timerSettings().reverseLaneOrder == false)
            #expect(h.engine.snapshot.reverseLaneOrder == false)
        }
    }

    @Test func reversingBackIsAnotherAuditedChange() async throws {
        try await withEngine { h in
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            let before = try h.auditRows().count
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = true }
            #expect(try h.auditRows().count == before)
            try h.engine.updateTimerSettings { $0.reverseLaneOrder = false }
            #expect(try h.auditRows().count == before + 1)
            #expect(h.engine.snapshot.reverseLaneOrder == false)
        }
    }
}

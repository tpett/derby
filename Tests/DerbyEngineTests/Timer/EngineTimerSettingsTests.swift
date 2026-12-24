import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerSettings")
struct EngineTimerSettingsTests {
    @Test func defaultsAreThirtySecondsAndTheIdentityMapping() async throws {
        try await withEngine { h in
            let settings = try h.engine.timerSettings()
            #expect(settings.resultTimeoutSeconds == 30)
            #expect(settings.laneMapping(laneCount: 4).sensors == [1, 2, 3, 4])
        }
    }

    @Test func choosingASensorInUseSwapsAndPersists() async throws {
        try await withEngine { h in
            try h.engine.assignTimerSensor(3, toLane: 1)
            #expect(try h.engine.timerSettings().laneMapping(laneCount: 4).sensors == [3, 2, 1, 4])
        }
    }

    @Test func aChangeIsOneAuditedUpdateOfTheTimerSettingsColumn() async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            try h.engine.assignTimerSensor(3, toLane: 1)
            let rows = try h.auditRows().dropFirst(before)
            #expect(rows.map(\.field) == ["timer_settings"])
            #expect(rows.map(\.entity) == ["settings"])
            #expect(rows.map(\.command) == ["update-timer-settings"])
            let stored = try h.storedTimerSettings()
            #expect(stored == rows.first?.new)
        }
    }

    @Test func aMappingFollowsTheLaneCount() async throws {
        try await withEngine { h in
            try h.engine.assignTimerSensor(3, toLane: 1)
            try h.engine.updateSettings { $0.laneCount = 3 }
            #expect(try h.engine.timerSettings().laneMapping(laneCount: 3).sensors == [3, 2, 1])
            #expect(try h.engine.timerSettings().laneMapping(laneCount: 4).sensors == [3, 2, 1, 4])
        }
    }

    @Test func eventSettingsEditsKeepTheTimerSettings() async throws {
        try await withEngine { h in
            try h.engine.assignTimerSensor(3, toLane: 1)
            try h.engine.updateTimerSettings { $0.resultTimeoutSeconds = 45 }
            try h.engine.updateSettings { $0.showPhotos.toggle() }
            let settings = try h.engine.timerSettings()
            #expect(settings.resultTimeoutSeconds == 45)
            #expect(settings.laneMapping(laneCount: 4).sensors == [3, 2, 1, 4])
        }
    }

    @Test(arguments: [(0, 1), (-1, 1), (1, 0), (1, 5)])
    func anOutOfRangeChoiceIsRefusedAndWritesNothing(sensor: Int, lane: Int) async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            #expect(throws: EngineError.invalidTimerSettings) {
                try h.engine.assignTimerSensor(sensor, toLane: lane)
            }
            #expect(try h.auditRows().count == before)
            let stored = try h.storedTimerSettings()
            #expect(stored == nil)
        }
    }

    @Test(arguments: [0, -1])
    func aTimeoutBelowOneSecondIsRefused(seconds: Int) async throws {
        try await withEngine { h in
            #expect(throws: EngineError.invalidTimerSettings) {
                try h.engine.updateTimerSettings { $0.resultTimeoutSeconds = seconds }
            }
            let stored = try h.storedTimerSettings()
            #expect(stored == nil)
        }
    }

    @Test func aNoOpEditWritesNothing() async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            try h.engine.updateTimerSettings { _ in }
            try h.engine.assignTimerSensor(2, toLane: 2)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func storedJSONThatCannotBeReadIsReported() async throws {
        try await withEngine { h in
            try h.store.perform("seed", at: at(1)) { tx in
                var record = try tx.settingsRecord()
                record.timerSettings = "not json"
                try tx.update(
                    record,
                    changes: [FieldChange(field: "timer_settings", old: nil, new: "not json")],
                    reason: nil)
            }
            #expect(throws: EngineError.invalidTimerSettings) { _ = try h.engine.timerSettings() }
        }
    }

    @Test(arguments: [
        #"{"sensors":[1,1,3,4]}"#, #"{"sensors":[0,1]}"#, #"{"sensors":[-1,2]}"#,
        #"{"resultTimeoutSeconds":0}"#, #"{"resultTimeoutSeconds":-5}"#, #"{"sensors":"x"}"#,
        #"{"resultTimeoutSeconds":"30"}"#, "not json", "",
    ])
    func storedSettingsThatBreakTheRulesAreReported(json: String) async throws {
        try await withEngine { h in
            try h.storeTimerSettings(json)
            #expect(throws: EngineError.invalidTimerSettings) { _ = try h.engine.timerSettings() }
        }
    }

    @Test func aResultIsStillSavedWithIdentityMappingWhileTheStoredSettingsAreInvalid() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            try rig.h.storeTimerSettings(#"{"sensors":[2,2,3,4]}"#)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000, 2: 3_200_000])))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, nil, nil])
            #expect(runs.map(\.lane) == [1, 2, 3, 4])
            #expect(rig.warnings == [.invalidTimerSettings])
        }
    }

    @Test func armingStillWorksWithIdentityMappingWhileTheStoredSettingsAreInvalid() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged, lanes: [1, 2])
            try rig.h.storeTimerSettings("not json")
            await rig.adapter.clearCalls()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(await rig.adapter.calls == [.reset, .arm([1, 2])])
            #expect(rig.warnings == [.invalidTimerSettings])
        }
    }

    @Test func theDefaultTimeoutAppliesWhileTheStoredSettingsAreInvalid() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            try rig.h.storeTimerSettings(#"{"resultTimeoutSeconds":0}"#)
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(rig.warnings == [.invalidTimerSettings])
            #expect(rig.scheduler.pendingDelays == [30])
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
        }
    }

    @Test func anEditReplacesInvalidStoredSettings() async throws {
        try await withEngine { h in
            try h.storeTimerSettings("not json")
            try h.engine.updateTimerSettings { _ in }
            #expect(try h.engine.timerSettings() == TimerSettings())
        }
    }
}

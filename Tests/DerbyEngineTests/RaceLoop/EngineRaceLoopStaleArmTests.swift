import DerbyCore
import DerbyTimer
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopStaleArm")
struct EngineRaceLoopStaleArmTests {
    private func arming(_ rig: ControlledRig, _ heat: SeededHeat) -> Task<EngineError?, Never> {
        Task { @MainActor in
            do { try await rig.engine.arm(heat: heat.id) } catch { return error as? EngineError }
            return nil
        }
    }

    @Test func aLineupEditedWhileTheTimerWasArmingIsNotMarkedArmed() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let task = arming(rig, heat)
            await rig.timer.waitForCall(.reset)
            try rig.engine.unstage(heat: heat.id)
            let other = try rig.h.addEntry(number: 777)
            try await rig.h.store.database.write {
                try $0.execute(
                    sql: "UPDATE heat_lane SET entry_id = ? WHERE heat_id = ? AND lane = 1",
                    arguments: [other, heat.id])
            }
            try await rig.engine.stageHeat(heat.id)
            latch.open()
            #expect(await task.value == .armingSuperseded(heat: Int64(heat.id)))
            #expect(try rig.h.status(heat) == .staged)
        }
    }

    @Test func aSensorMappingChangedWhileTheTimerWasArmingIsNotMarkedArmed() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let task = arming(rig, heat)
            await rig.timer.waitForCall(.reset)
            try rig.engine.assignTimerSensor(2, toLane: 1)
            latch.open()
            #expect(await task.value == .armingSuperseded(heat: Int64(heat.id)))
            #expect(try rig.h.status(heat) == .staged)
        }
    }

    @Test func aCarWithdrawnWhileTheTimerWasArmingSupersedesIt() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let task = arming(rig, heat)
            await rig.timer.waitForCall(.reset)
            try rig.h.retire(heat.entries[3]!, removed: false)
            latch.open()
            #expect(await task.value == .armingSuperseded(heat: Int64(heat.id)))
        }
    }

    @Test func anUnchangedLineupRestagedWhileArmingStillArms() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let task = arming(rig, heat)
            await rig.timer.waitForCall(.reset)
            try rig.engine.unstage(heat: heat.id)
            try await rig.engine.stageHeat(heat.id)
            latch.open()
            #expect(await task.value == nil)
            #expect(try rig.h.status(heat) == .armed)
        }
    }
}

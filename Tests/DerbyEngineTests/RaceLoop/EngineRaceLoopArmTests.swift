import DerbyCore
import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopArming")
struct EngineRaceLoopArmTests {
    @Test func armingResetsThenArmsTheTimerAndMarksTheHeatArmed() async throws {
        try await withTimerRig { rig in
            let heat = try rig.h.raceHeat(.staged, lanes: [1, 2, 4])
            await rig.adapter.clearCalls()
            try await rig.engine.arm(heat: heat.id)
            #expect(await rig.adapter.calls == [.reset, .arm([1, 2, 4])])
            #expect(try rig.h.status(heat) == .armed)
            #expect(rig.h.snapshotStatus(heat) == .armed)
            #expect(try rig.h.auditRows(command: "arm-heat").map(\.new) == ["armed"])
        }
    }

    @Test(arguments: 2...4)
    func armsEveryLaneCountOfTheTrack(laneCount: Int) async throws {
        try await withTimerRig(laneCount: laneCount) { rig in
            let heat = try rig.h.raceHeat(.staged, lanes: Array(1...laneCount))
            try await rig.engine.arm(heat: heat.id)
            #expect(try rig.h.status(heat) == .armed)
        }
    }

    @Test func armingWithoutATimerIsRefusedAndLeavesTheHeatStaged() async throws {
        try await withTimerRig(attach: false) { rig in
            let heat = try rig.h.raceHeat(.staged)
            await #expect(throws: EngineError.timerNotAttached) {
                try await rig.engine.arm(heat: heat.id)
            }
            #expect(try rig.h.status(heat) == .staged)
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { $0 != .staged })
    func onlyAStagedHeatCanBeArmed(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let heat = try rig.h.raceHeat(status)
            await #expect(throws: EngineError.heatNotArmable(status)) {
                try await rig.engine.arm(heat: heat.id)
            }
            #expect(try rig.h.status(heat) == status)
        }
    }

    @Test func aStagedHeatHoldingAPendingResultCannotBeArmed() async throws {
        try await withTimerRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            try rig.h.seedPending(heat, standardTimes)
            await rig.adapter.clearCalls()
            await #expect(throws: EngineError.pendingResultExists(heat: heat.id)) {
                try await rig.engine.arm(heat: heat.id)
            }
            #expect(await rig.adapter.calls.isEmpty)
            #expect(try rig.h.status(heat) == .staged)
        }
    }

    @Test func aResultThatArrivedBeforeArmingFinishedIsDiscardedNotKept() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            rig.timer.emit(.result(laneResults([1: 3_000_000, 2: 3_100_000, 3: 3_200_000, 4: 3_300_000])))
            try await rig.engine.arm(heat: heat.id)
            #expect(try rig.h.status(heat) == .armed)
            #expect(try rig.h.runs(heat).isEmpty)
        }
    }

    @Test func aResultAfterArmingBecomesThePendingResultAndTheHeatStaysArmed() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            try await rig.engine.arm(heat: heat.id)
            await rig.emitAndWait(.result(laneResults([1: 3_000_000, 2: 3_100_000, 3: 3_200_000, 4: 3_300_000])))
            #expect(try rig.h.runs(heat).count == 4)
            #expect(try rig.h.status(heat) == .armed)
        }
    }

    @Test func aHeatUnstagedWhileTheTimerIsArmingIsNotMarkedArmed() async throws {
        try await withControlledRig { rig in
            let heat = try rig.h.raceHeat(.staged)
            let latch = Latch()
            rig.timer.resetLatch = latch
            let arming = Task { @MainActor in
                do { try await rig.engine.arm(heat: heat.id) } catch { return error as? EngineError }
                return nil
            }
            await rig.timer.waitForCall(.reset)
            try rig.engine.unstage(heat: heat.id)
            latch.open()
            #expect(await arming.value == .heatRefused(.illegalTransition(from: .queued)))
            #expect(try rig.h.status(heat) == .queued)
        }
    }
}

@MainActor
@Suite("EngineRaceLoopStageAndArm")
struct EngineRaceLoopStageAndArmTests {
    @Test func theSettingArmsTheHeatRightAfterStagingWhenATimerIsConnected() async throws {
        try await withTimerRig { rig in
            try rig.engine.updateSettings { $0.stageAndArm = true }
            let heat = try rig.h.raceHeat()
            await rig.adapter.clearCalls()
            #expect(try await rig.engine.stageHeat(heat.id) == .stagedAndArmed)
            #expect(try rig.h.status(heat) == .armed)
            #expect(await rig.adapter.calls == [.reset, .arm([1, 2, 3, 4])])
            #expect(rig.engine.displayEvent?.event == .staged)
        }
    }

    @Test func withTheSettingOffStagingNeverTouchesTheTimer() async throws {
        try await withTimerRig { rig in
            let heat = try rig.h.raceHeat()
            await rig.adapter.clearCalls()
            #expect(try await rig.engine.stageHeat(heat.id) == .staged)
            #expect(try rig.h.status(heat) == .staged)
            #expect(await rig.adapter.calls.isEmpty)
        }
    }

    @Test func withNoTimerAttachedOnlyStagingApplies() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.stageAndArm = true }
            let heat = try h.raceHeat()
            #expect(try await h.engine.stageHeat(heat.id) == .staged)
            #expect(try h.status(heat) == .staged)
        }
    }

    @Test func withTheTimerDisconnectedOnlyStagingApplies() async throws {
        try await withTimerRig { rig in
            try rig.engine.updateSettings { $0.stageAndArm = true }
            await rig.settle()
            rig.engine.handleTimerEvent(.disconnected(reason: nil))
            let heat = try rig.h.raceHeat()
            await rig.adapter.clearCalls()
            #expect(try await rig.engine.stageHeat(heat.id) == .staged)
            #expect(await rig.adapter.calls.isEmpty)
        }
    }

    @Test func aFailedArmKeepsTheHeatStagedAndSaysWhy() async throws {
        try await withTimerRig { rig in
            try rig.engine.updateSettings { $0.stageAndArm = true }
            let heat = try rig.h.raceHeat()
            try rig.h.seedPending(heat, standardTimes)
            let outcome = try await rig.engine.stageHeat(heat.id)
            #expect(outcome == .stagedArmFailed(.pendingResultExists(heat: heat.id)))
            #expect(try rig.h.status(heat) == .staged)
        }
    }
}

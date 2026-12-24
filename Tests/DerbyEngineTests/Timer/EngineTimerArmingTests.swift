import DerbyCore
import DerbyTimer
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerArming")
struct EngineTimerArmingTests {
    @Test func armingResetsThenArmsTheLanesHoldingCars() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged, lanes: [1, 2, 4])
            await rig.adapter.clearCalls()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(await rig.adapter.calls == [.reset, .arm([1, 2, 4])])
        }
    }

    @Test(arguments: 2...4)
    func armsEveryLaneOfTheTrack(laneCount: Int) async throws {
        try await withTimerRig(laneCount: laneCount) { rig in
            let seeded = try rig.h.addHeat(status: .staged, lanes: Array(1...laneCount))
            await rig.adapter.clearCalls()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(await rig.adapter.calls == [.reset, .arm(Set(1...laneCount))])
        }
    }

    @Test func armsTheSensorsMappedToTheOccupiedLanes() async throws {
        try await withTimerRig { rig in
            try rig.engine.assignTimerSensor(7, toLane: 2)
            try rig.engine.assignTimerSensor(3, toLane: 1)
            let seeded = try rig.h.addHeat(status: .staged, lanes: [1, 2])
            await rig.adapter.clearCalls()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(await rig.adapter.calls == [.reset, .arm([3, 7])])
        }
    }

    @Test(arguments: HeatStatus.allCases)
    func onlyAStagedOrArmedHeatCanBeArmed(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            await rig.adapter.clearCalls()
            if status == .staged || status == .armed {
                try await rig.engine.armTimer(heat: seeded.heat)
                #expect(await rig.adapter.calls == [.reset, .arm([1, 2, 3, 4])])
            } else {
                await #expect(throws: EngineError.heatNotArmable(status)) {
                    try await rig.engine.armTimer(heat: seeded.heat)
                }
                #expect(await rig.adapter.calls.isEmpty)
            }
            #expect(try rig.h.heatStatus(seeded.heat) == status)
        }
    }

    @Test func armingAnUnknownHeatIsRefused() async throws {
        try await withTimerRig { rig in
            await rig.adapter.clearCalls()
            await #expect(throws: EngineError.heatNotFound(99)) {
                try await rig.engine.armTimer(heat: 99)
            }
            #expect(await rig.adapter.calls.isEmpty)
        }
    }

    @Test func armingWithoutATimerIsRefused() async throws {
        try await withTimerRig(attach: false) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            await #expect(throws: EngineError.timerNotAttached) {
                try await rig.engine.armTimer(heat: seeded.heat)
            }
        }
    }

    @Test func aTimerThatRefusesToArmSurfacesAsACommandFailure() async throws {
        try await withTimerRig(attach: false) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.attachTimer(rig.adapter, scheduler: rig.scheduler)
            await rig.sim.disconnect()
            await #expect(throws: EngineError.self) {
                try await rig.engine.armTimer(heat: seeded.heat)
            }
            #expect(try rig.h.heatStatus(seeded.heat) == .staged)
        }
    }

    @Test func armingNeverChangesTheHeatOrWritesAnAuditRow() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            let before = try rig.h.auditRows().count
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(try rig.h.heatStatus(seeded.heat) == .staged)
            #expect(try rig.h.auditRows().count == before)
        }
    }

    @Test func aResultResentOnResetIsDiscardedBeforeTheHeatIsArmed() async throws {
        try await withTimerRig(faults: [.earlyResult]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            await rig.settle()
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
            #expect(rig.warnings == [.heat(.resultDiscardedBeforeArmed)])
        }
    }

    @Test func theResendDoesNotBlockTheRealResultOfTheArmedHeat() async throws {
        try await withTimerRig(faults: [.earlyResult]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            await rig.settle()
            try rig.h.setHeatStatus(seeded.heat, .armed)
            rig.engine.handleTimerEvent(
                .result(laneResults([1: 3_000_000, 2: 3_100_000, 3: 3_200_000, 4: 3_300_000])))
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
            #expect(rig.warnings == [.heat(.resultDiscardedBeforeArmed)])
        }
    }
}

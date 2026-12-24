import DerbyCore
import DerbyTimer
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerTestRun")
struct EngineTimerTestRunTests {
    @Test(arguments: 2...4)
    func aTestRunArmsEveryMappedSensorWithNoHeat(laneCount: Int) async throws {
        try await withTimerRig(laneCount: laneCount) { rig in
            await rig.adapter.clearCalls()
            try await rig.engine.startTestRun()
            #expect(await rig.adapter.calls == [.reset, .arm(Set(1...laneCount))])
            #expect(rig.engine.timerState.testRunActive)
        }
    }

    @Test func aTestRunArmsTheMappedSensors() async throws {
        try await withTimerRig(laneCount: 2) { rig in
            try rig.engine.assignTimerSensor(6, toLane: 1)
            await rig.adapter.clearCalls()
            try await rig.engine.startTestRun()
            #expect(await rig.adapter.calls == [.reset, .arm([2, 6])])
        }
    }

    @Test func rawLaneTimesAreShownAsTheyArriveAndNothingIsSaved() async throws {
        try await withTimerRig { rig in
            try rig.engine.assignTimerSensor(2, toLane: 1)
            let auditBefore = try rig.h.auditRows().count
            try await rig.engine.startTestRun()
            try await rig.sim.runHeat()
            await rig.settle()
            let shown = rig.engine.timerState.testRunResults
            #expect(shown.map(\.lane) == [1, 2, 3, 4])
            #expect(shown.allSatisfy { ($0.time ?? 0) > 0 })
            #expect(rig.warnings.isEmpty)
            #expect(try rig.h.auditRows().count == auditBefore)
            let (heats, runs) = try rig.h.store.database.read { db in
                (
                    try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM heat")!,
                    try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM run")!
                )
            }
            #expect(heats == 0 && runs == 0)
        }
    }

    @Test func aStagedHeatReceivesNothingFromATestRun() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.startTestRun()
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_000_000])))
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
            #expect(rig.engine.timerState.testRunResults.map(\.time) == [3_000_000])
            #expect(rig.warnings.isEmpty)
        }
    }

    @Test func aGateDuringATestRunIsNotAWarning() async throws {
        try await withTimerRig { rig in
            try await rig.engine.startTestRun()
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(rig.warnings.isEmpty)
            #expect(rig.scheduler.pendingDelays.isEmpty)
        }
    }

    @Test(arguments: HeatStatus.allCases)
    func aTestRunIsRefusedWhileAHeatIsArmedOrRunning(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            await rig.adapter.clearCalls()
            if status == .armed || status == .running {
                await #expect(throws: EngineError.testRunBlocked(heat: seeded.heat)) {
                    try await rig.engine.startTestRun()
                }
                #expect(await rig.adapter.calls.isEmpty)
                #expect(!rig.engine.timerState.testRunActive)
            } else {
                try await rig.engine.startTestRun()
                #expect(rig.engine.timerState.testRunActive)
            }
        }
    }

    @Test func aTestRunWithoutATimerIsRefused() async throws {
        try await withTimerRig(attach: false) { rig in
            await #expect(throws: EngineError.timerNotAttached) {
                try await rig.engine.startTestRun()
            }
        }
    }

    @Test func stoppingTheTestRunSendsLaterResultsBackToTheNormalRules() async throws {
        try await withTimerRig { rig in
            try await rig.engine.startTestRun()
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_000_000])))
            rig.engine.stopTestRun()
            #expect(!rig.engine.timerState.testRunActive)
            #expect(rig.engine.timerState.testRunResults.isEmpty)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_000_000])))
            #expect(rig.warnings == [.heat(.resultIgnoredNotArmed)])
        }
    }

    @Test func armingAHeatEndsTheTestRun() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.startTestRun()
            try await rig.engine.armTimer(heat: seeded.heat)
            #expect(!rig.engine.timerState.testRunActive)
        }
    }
}

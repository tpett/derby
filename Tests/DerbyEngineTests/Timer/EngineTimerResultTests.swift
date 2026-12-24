import DerbyCore
import DerbyTimer
import Testing

@testable import DerbyEngine

private let fourTimes = laneResults([1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])

@MainActor
@Suite("EngineTimerResults")
struct EngineTimerResultTests {
    @Test(arguments: [HeatStatus.armed, .running])
    func aResultIsSavedAsPendingRunsAndTheHeatStaysPut(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            rig.engine.handleTimerEvent(.result(fourTimes))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.lane) == [1, 2, 3, 4])
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            #expect(runs.map(\.entryID) == (1...4).map { seeded.entries[$0]! })
            #expect(runs.allSatisfy { $0.acceptedAt == nil && $0.source == .timer && $0.outcome == .finished })
            #expect(try rig.h.heatStatus(seeded.heat) == status)
            #expect(rig.warnings.isEmpty)
        }
    }

    @Test func aResultIsWrittenInOneAuditedTransaction() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            let before = try rig.h.auditRows().count
            rig.engine.handleTimerEvent(.result(fourTimes))
            let rows = try rig.h.auditRows().dropFirst(before)
            #expect(rows.count == 4)
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(Set(rows.map(\.command)) == ["timer-result"])
            #expect(Set(rows.map(\.entity)) == ["run"])
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
        }
    }

    @Test func theMappingDecidesWhichLaneGetsWhichSensorsTime() async throws {
        try await withTimerRig { rig in
            try rig.engine.assignTimerSensor(2, toLane: 1)
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.result(fourTimes))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.timeUs) == [3_200_000, 3_100_000, 3_300_000, 3_400_000])
        }
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func aResultForAHeatThatIsNotInPlayIsIgnoredWithAWarning(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            rig.engine.handleTimerEvent(.result(fourTimes))
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
            #expect(rig.warnings == [.heat(.resultIgnoredNotArmed)])
        }
    }

    @Test func aResultWithNoHeatAtAllIsIgnoredWithAWarning() async throws {
        try await withTimerRig { rig in
            rig.engine.handleTimerEvent(.result(fourTimes))
            #expect(rig.warnings == [.heat(.resultIgnoredNotArmed)])
        }
    }

    @Test func aResultBeforeTheHeatIsArmedIsDiscardedWithAWarning() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            rig.engine.handleTimerEvent(.result(fourTimes))
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
            #expect(rig.warnings == [.heat(.resultDiscardedBeforeArmed)])
        }
    }

    @Test func aWarnedResultWritesNothing() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .staged)
            let before = try rig.h.auditRows().count
            rig.engine.handleTimerEvent(.result(fourTimes))
            #expect(try rig.h.auditRows().count == before)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func aSecondResultKeepsTheFirstAndWarns(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            rig.engine.handleTimerEvent(.result(fourTimes))
            rig.engine.handleTimerEvent(.result(laneResults([1: 2_000_000, 2: 2_100_000, 3: 2_200_000, 4: 2_300_000])))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.count == 4)
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            #expect(rig.warnings == [.heat(.duplicateResultKeptFirst)])
        }
    }

    @Test func aLaneTheTimerLeftBlankStaysBlankForTheOperator() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000, 2: 3_200_000, 3: nil, 4: 3_400_000])))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, nil, 3_400_000])
            #expect(runs[2].outcome == .finished)
            #expect(rig.warnings.isEmpty)
        }
    }

    @Test func aCarLaneMissingFromTheResultIsBlank() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000])))
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.timeUs) == [3_100_000, nil, nil, nil])
        }
    }

    @Test func aTimeInAnEmptyLaneIsFlaggedAndNotSaved() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed, lanes: [1, 2])
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000, 2: 3_200_000, 3: 2_900_000])))
            #expect(try rig.h.runs(heat: seeded.heat).map(\.lane) == [1, 2])
            #expect(rig.warnings == [.timeInEmptyLane(lane: 3, timeUs: 2_900_000)])
        }
    }

    @Test func aSensorWithNoLaneIsFlagged() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000, 9: 2_900_000])))
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
            #expect(rig.warnings == [.unmappedSensor(9)])
        }
    }

    @Test func aNewResultGetsTheNextAttemptNumber() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed, lanes: [1])
            try rig.h.addRun(entryID: seeded.entries[1]!, heat: seeded.heat, attempt: 1, accepted: true)
            rig.engine.handleTimerEvent(.result(laneResults([1: 3_100_000])))
            let pending = try rig.h.runs(heat: seeded.heat).filter { $0.acceptedAt == nil }
            #expect(pending.map(\.attempt) == [2])
        }
    }

    @Test func gateOpeningMovesAnArmedHeatToRunning() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            #expect(rig.warnings.isEmpty)
            let rows = try rig.h.auditRows().filter { $0.command == "timer-gate-opened" }
            #expect(rows.map(\.field) == ["status"])
            #expect(rows.map(\.old) == ["armed"])
            #expect(rows.map(\.new) == ["running"])
        }
    }

    @Test(arguments: [HeatStatus.queued, .staged, .done, .voided])
    func gateOpeningOnAnyOtherHeatWarnsAndChangesNothing(status: HeatStatus) async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: status)
            let before = try rig.h.auditRows().count
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(try rig.h.heatStatus(seeded.heat) == status)
            #expect(rig.warnings == [.heat(.gateIgnoredNotArmed)])
            #expect(try rig.h.auditRows().count == before)
        }
    }

    @Test func aRunningHeatStaysRunningWhenTheGateIsReportedAgain() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .running)
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            #expect(rig.warnings.isEmpty)
        }
    }

    @Test func aSimulatedHeatRunsFromArmToPendingResultThroughTheEventStream() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.openGate()
            await rig.sim.finishRace()
            await rig.settle()
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.lane) == [1, 2, 3, 4])
            #expect(runs.allSatisfy { (2_750_000...3_250_000).contains($0.timeUs ?? 0) })
            #expect(rig.warnings.isEmpty)
        }
    }

    @Test func aSimulatedMissingLaneArrivesBlank() async throws {
        try await withTimerRig(faults: [.missingLane(3)]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            let runs = try rig.h.runs(heat: seeded.heat)
            #expect(runs.map(\.timeUs).map { $0 == nil } == [false, false, true, false])
        }
    }

    @Test func aSimulatedDuplicateResultKeepsTheFirst() async throws {
        try await withTimerRig(faults: [.duplicateResult]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
            #expect(rig.warnings == [.heat(.duplicateResultKeptFirst)])
        }
    }

    @Test func aSimulatedTimerThatNeverReportsTheGateStillDeliversTheResultToAnArmedHeat() async throws {
        try await withTimerRig(faults: [.noGateEvent]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            #expect(try rig.h.heatStatus(seeded.heat) == .armed)
            #expect(try rig.h.runs(heat: seeded.heat).count == 4)
        }
    }
}

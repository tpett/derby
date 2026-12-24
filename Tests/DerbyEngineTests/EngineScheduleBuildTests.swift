import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct EngineScheduleBuildTests {
    @Test(arguments: 2...4) func everyCarRunsOnceInEveryLane(laneCount: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = laneCount }
            let cars = try h.addReadyCars(5)
            let result = try h.engine.buildSchedule(seed: 7)
            let heats = try h.storedHeats(laneCount: laneCount)
            #expect(heats.count == max(5, laneCount))
            #expect(result.totalHeats == heats.count)
            #expect(heats.map(\.sequence) == Array(1...heats.count))
            #expect(heats.allSatisfy { $0.status == .queued && $0.kind == .scheduled && $0.counts })
            let coverage = laneCoverage(heats, laneCount: laneCount)
            for car in cars { #expect(coverage[car.rawValue] == Array(1...laneCount)) }
        }
    }

    @Test func aMixedBuildMakesOneOfficialGroupThenOpen() async throws {
        try await withEngine { h in
            try h.addReadyCars(5, level: 1)
            try h.addReadyCars(3, level: 2)
            try h.addReadyCars(2, class: .open)
            try h.engine.buildSchedule(seed: 1)
            let groups = try h.storedHeats().map(\.group)
            #expect(groups == Array(repeating: "official", count: 8) + ["open", "open", "open", "open"])
        }
    }

    @Test func aSeparateBuildFollowsTheLevelOrderThenOpen() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.grouping = .separate }
            try h.addReadyCars(4, level: 2)
            try h.addReadyCars(4, level: 1)
            try h.addReadyCars(1, class: .open)
            try h.engine.buildSchedule(seed: 1)
            let groups = try h.storedHeats().map(\.group)
            #expect(
                groups == Array(repeating: "level-1", count: 4)
                    + Array(repeating: "level-2", count: 4) + Array(repeating: "open", count: 4))
        }
    }

    @Test func aSeparateBuildSkipsEmptyLevels() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.grouping = .separate }
            try h.addReadyCars(4, level: 3)
            try h.engine.buildSchedule(seed: 1)
            #expect(Set(try h.storedHeats().map(\.group)) == ["level-3"])
        }
    }

    @Test func openCarsAreLeftOutWhenTheOpenClassIsOff() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            let open = try h.addReadyCar(number: 20, class: .open)
            try h.forceOpenClass(enabled: false)
            let result = try h.engine.buildSchedule(seed: 1)
            #expect(result.excluded.map(\.entryID) == [open])
            #expect(result.excluded.map(\.reason) == [.openClassDisabled])
            #expect(try h.storedHeats().allSatisfy { $0.group == "official" })
        }
    }

    @Test func theBuildReportsTheCarsItLeftOut() async throws {
        try await withEngine { h in
            let ready = try h.addReadyCars(4)
            let absent = try h.addReadyCar(number: 11)
            let withdrawn = try h.addReadyCar(number: 12)
            let removed = try h.addReadyCar(number: 13)
            try h.engine.setCheckedIn(absent, false)
            try h.engine.withdraw(withdrawn)
            try h.engine.remove(removed, reason: nil)
            let result = try h.engine.buildSchedule(seed: 1)
            #expect(
                result.excluded.map(\.entryID) == [absent, withdrawn, removed])
            #expect(
                result.excluded.map(\.reason) == [
                    .status(.notHere), .status(.withdrawn), .status(.removed),
                ])
            let scheduled = Set(try h.storedHeats().flatMap(\.lanes).compactMap { $0 })
            #expect(scheduled == Set(ids(ready)))
        }
    }

    @Test func anOverriddenCarIsScheduledAndReported() async throws {
        try await withEngine { h in
            try h.addReadyCars(3)
            let late = try h.addReadyCar(number: 9)
            try h.engine.setCheckedIn(late, false)
            try h.engine.setOverrideReady(late, true, reason: "judge ruled")
            let result = try h.engine.buildSchedule(seed: 1)
            #expect(result.overridden == [late])
            #expect(result.excluded.isEmpty)
            #expect(try h.storedHeats().flatMap(\.lanes).contains(late.rawValue))
        }
    }

    @Test func anUnnumberedCarIsScheduledLikeAnyOther() async throws {
        try await withEngine { h in
            try h.addReadyCars(3)
            let unnumbered = try h.addReadyCar(number: nil)
            try h.engine.buildSchedule(seed: 1)
            let coverage = laneCoverage(try h.storedHeats(), laneCount: 4)
            #expect(coverage[unnumbered.rawValue] == [1, 2, 3, 4])
        }
    }

    @Test func aBuildWithNoSchedulableCarsIsRefused() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1)
            let before = try h.auditRows().count
            #expect(throws: EngineError.noSchedulableCars) { try h.engine.buildSchedule(seed: 1) }
            #expect(try h.auditRows().count == before)
            #expect(try h.rowCount("schedule") == 0)
        }
    }

    @Test func theSavedSeedAndOffsetsDescribeTheSchedule() async throws {
        try await withEngine { h in
            try h.addReadyCars(6)
            let result = try h.engine.buildSchedule(seed: UInt64.max - 3)
            let saved = try #require(try h.storedSchedules().first)
            #expect(saved.seed == UInt64.max - 3)
            #expect(saved.grouping == .mixed)
            #expect(saved.createdAt == at(5_000))
            #expect(saved.offsets.count == 4)
            #expect(result.seed == saved.seed)
            let heats = try h.storedHeats()
            #expect(
                try Set(h.store.database.read { try HeatRecord.fetchAll($0).compactMap(\.scheduleID) })
                    == [saved.id!])
            #expect(heats.count == 6)
        }
    }

    @Test func aRandomSeedIsSavedAndReproducesTheSchedule() async throws {
        try await withEngine { h in
            try h.addReadyCars(9)
            let first = try h.engine.buildSchedule()
            let lanes = try h.storedHeats().map(\.lanes)
            #expect(try h.storedSchedules().map(\.seed) == [first.seed])
            try h.engine.buildSchedule(seed: first.seed)
            #expect(try h.storedHeats().map(\.lanes) == lanes)
        }
    }

    @Test func theSnapshotExposesTheSeedAndHeats() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.schedule.heats.isEmpty)
            #expect(h.engine.snapshot.schedule.seed == nil)
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 99)
            let snapshot = h.engine.snapshot.schedule
            #expect(snapshot.seed == 99)
            #expect(snapshot.heats.map(\.sequence) == Array(1...5))
            #expect(
                snapshot.heats.map { $0.lanes.map { $0?.rawValue } }
                    == (try h.storedHeats()).map(\.lanes))
        }
    }

    @Test func aBuildIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            try h.addReadyCars(4)
            let before = try h.auditRows().count
            try h.engine.buildSchedule(seed: 1)
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["build-schedule"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "schedule" }.count == 1)
            #expect(rows.filter { $0.entity == "heat" }.count == 4)
            #expect(rows.filter { $0.entity == "heat_lane" }.count == 16)
        }
    }

    @Test func thePreviewMatchesTheBuildAndWritesNothing() async throws {
        try await withEngine { h in
            try h.addReadyCars(7)
            try h.addReadyCar(number: 30, class: .open)
            let absent = try h.addReadyCar(number: 31)
            try h.engine.setCheckedIn(absent, false)
            let audit = try h.auditRows().count
            let preview = try h.engine.previewSchedule()
            #expect(try h.auditRows().count == audit)
            #expect(try h.rowCount("heat") == 0)
            let built = try h.engine.buildSchedule(seed: 5)
            #expect(preview.totalHeats == built.totalHeats)
            #expect(preview.totalHeats == 7 + 4)
            #expect(preview.excluded == built.excluded)
            #expect(preview.excluded.map(\.entryID) == [absent])
        }
    }

    @Test func thePreviewFollowsTheLaneCount() async throws {
        try await withEngine { h in
            try h.addReadyCars(2)
            #expect(try h.engine.previewSchedule().totalHeats == 4)
            try h.engine.updateSettings { $0.laneCount = 2 }
            #expect(try h.engine.previewSchedule().totalHeats == 2)
        }
    }
}

@MainActor
struct EngineScheduleRebuildTests {
    @Test func aRebuildReplacesTheScheduleAndItsOneOffHeats() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            try h.engine.addOneOffHeat(lanes: [cars[0], nil, nil, nil])
            let late = try h.addReadyCar(number: 40)
            try h.engine.buildSchedule(seed: 2)
            let heats = try h.storedHeats()
            #expect(heats.count == 6)
            #expect(heats.allSatisfy { $0.kind == .scheduled })
            #expect(heats.map(\.sequence) == Array(1...6))
            #expect(laneCoverage(heats, laneCount: 4)[late.rawValue] == [1, 2, 3, 4])
            #expect(try h.storedSchedules().count == 1)
            #expect(try h.storedSchedules().first?.seed == 2)
            #expect(try h.rowCount("heat_lane") == 24)
        }
    }

    @Test func aRebuildFollowsTheCurrentRoster() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            try h.engine.withdraw(cars[0])
            let result = try h.engine.buildSchedule(seed: 1)
            #expect(result.excluded.map(\.entryID) == [cars[0]])
            #expect(laneCoverage(try h.storedHeats(), laneCount: 4)[cars[0].rawValue] == nil)
        }
    }

    @Test func aRebuildMayChangeGroupingAndLaneCountBeforeRacing() async throws {
        try await withEngine { h in
            try h.addReadyCars(4, level: 1)
            try h.addReadyCars(4, level: 2)
            try h.engine.buildSchedule(seed: 1)
            try h.engine.updateSettings {
                $0.grouping = .separate
                $0.laneCount = 3
            }
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats(laneCount: 3)
            #expect(Set(heats.map(\.group)) == ["level-1", "level-2"])
            #expect(try h.storedSchedules().map(\.grouping) == [.separate])
        }
    }

    @Test func aRebuildIsRefusedOnceAHeatIsAccepted() async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let first = try #require(try h.storedHeats().first)
            try h.acceptHeat(first.id)
            let heats = try h.storedHeats()
            let audit = try h.auditRows().count
            #expect(throws: EngineError.scheduleLocked) { try h.engine.buildSchedule(seed: 2) }
            #expect(try h.storedHeats() == heats)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test(arguments: [HeatStatus.voided, .done]) func aVoidedOrDoneHeatWithRunsLocksTheBuild(
        status: HeatStatus
    ) async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let first = try #require(try h.storedHeats().first)
            try h.acceptHeat(first.id)
            try h.setHeatStatus(first.id, status)
            #expect(throws: EngineError.scheduleLocked) { try h.engine.buildSchedule(seed: 2) }
        }
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func aRebuildIsRefusedWhileAHeatIsInProgress(status: HeatStatus) async throws {
        try await withEngine { h in
            try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heat = try #require(try h.storedHeats().first)
            try h.setHeatStatus(heat.id, status)
            let heats = try h.storedHeats()
            #expect(throws: EngineError.heatInProgress(heatID: Int(heat.id))) {
                try h.engine.buildSchedule(seed: 2)
            }
            #expect(try h.storedHeats() == heats)
        }
    }

    @Test func aPendingResultThatNeverCountedDoesNotLockTheBuild() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heat = try #require(try h.storedHeats().first)
            try h.addPendingRun(heat.id, entry: cars[0].rawValue)
            try h.setHeatStatus(heat.id, .queued)
            try h.engine.buildSchedule(seed: 2)
            #expect(try h.rowCount("run") == 0)
            #expect(try h.rowCount("heat") == 5)
        }
    }

    @Test func aRefusedRebuildLeavesTheOldScheduleWhole() async throws {
        try await withEngine { h in
            let cars = try h.addReadyCars(5)
            try h.engine.buildSchedule(seed: 1)
            let heats = try h.storedHeats()
            for car in cars { try h.engine.withdraw(car) }
            #expect(throws: EngineError.noSchedulableCars) { try h.engine.buildSchedule(seed: 2) }
            #expect(try h.storedHeats() == heats)
            #expect(try h.storedSchedules().count == 1)
        }
    }
}

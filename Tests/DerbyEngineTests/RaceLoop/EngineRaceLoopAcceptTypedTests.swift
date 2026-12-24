import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopAcceptTyped")
struct EngineRaceLoopAcceptTypedTests {
    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func typedTimesAreAcceptedFromStagedArmedOrRunning(status: HeatStatus) async throws {
        try await withEngine(now: at(7_000)) { h in
            let heat = try h.raceHeat(status)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            let runs = try h.runs(heat)
            #expect(runs.map(\.lane) == [1, 2, 3, 4])
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            #expect(runs.map(\.entryID) == (1...4).map { heat.entries[$0]! })
            #expect(runs.allSatisfy { $0.acceptedAt == at(7_000) && $0.source == .manual })
            #expect(runs.allSatisfy { $0.outcome == .finished && $0.attempt == 1 })
            #expect(try h.status(heat) == .done)
            #expect(h.snapshotStatus(heat) == .done)
            #expect(h.engine.snapshot.racingStarted)
        }
    }

    @Test func acceptingIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            let rows = try h.auditRows(command: "accept-heat")
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "run" }.count == 4)
            #expect(rows.contains { $0.entity == "heat" && $0.field == "status" && $0.new == "done" })
        }
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func aHeatNotInPlayCannotBeAccepted(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            let before = try h.auditRows().count
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.accept(heat: heat.id, typed: fourTyped)
            }
            #expect(try h.runs(heat).isEmpty)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func typedTimesReplaceAPendingTimerResult() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, standardTimes)
            try h.engine.accept(heat: heat.id, typed: typed([1: "2.5", 2: "2.6", 3: "2.7", 4: "2.8"]))
            let runs = try h.runs(heat)
            #expect(runs.count == 4)
            #expect(runs.map(\.timeUs) == [2_500_000, 2_600_000, 2_700_000, 2_800_000])
            #expect(runs.allSatisfy { $0.source == .manual && $0.acceptedAt != nil })
        }
    }

    @Test func theOrderOfTheTypedLanesDoesNotMatter() async throws {
        try await withEngine { h in
            let forward = try h.raceHeat(.staged, sequence: 1)
            let backward = try h.raceHeat(sequence: 2)
            try h.engine.accept(heat: forward.id, typed: fourTyped)
            try await h.engine.stageHeat(backward.id)
            try h.engine.accept(heat: backward.id, typed: Array(fourTyped.reversed()))
            #expect(try h.runs(forward).map(\.timeUs) == h.runs(backward).map(\.timeUs))
            #expect(try h.runs(backward).map(\.lane) == [1, 2, 3, 4])
        }
    }

    @Test(arguments: [LaneOutcome.dnf, .jumpedRail, .disabled])
    func anUnfinishedOutcomeNeedsNoTime(outcome: LaneOutcome) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(
                heat: heat.id, typed: typed([1: "3.1", 2: "3.2", 3: "3.3"], outcomes: [4: outcome]))
            let last = try #require(try h.runs(heat).last)
            #expect(last.lane == 4 && last.outcome == outcome && last.timeUs == nil)
        }
    }

    @Test(arguments: 2...4)
    func everyLaneCountIsAcceptedAndRowsStayInLaneOrder(laneCount: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = laneCount }
            let heat = try h.raceHeat(.staged, lanes: Array(1...laneCount))
            let times = Dictionary(uniqueKeysWithValues: (1...laneCount).map { ($0, "3.\($0)") })
            try h.engine.accept(heat: heat.id, typed: typed(times))
            #expect(try h.runs(heat).map(\.lane) == Array(1...laneCount))
        }
    }

    @Test func aRunLaneThatHoldsNoCarGetsNoRow() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1, 3])
            try h.engine.accept(heat: heat.id, typed: typed([1: "3.1", 3: "3.3"]))
            #expect(try h.runs(heat).map(\.lane) == [1, 3])
        }
    }

    @Test(arguments: [true, false])
    func aWithdrawnOrRemovedCarsLaneStaysEmpty(removed: Bool) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.retire(heat.entries[2]!, removed: removed)
            try h.engine.accept(heat: heat.id, typed: typed([1: "3.1", 3: "3.3", 4: "3.4"]))
            #expect(try h.runs(heat).map(\.lane) == [1, 3, 4])
            #expect(try h.status(heat) == .done)
        }
    }

    @Test(arguments: [true, false])
    func aTimeTypedForAWithdrawnOrRemovedCarsLaneIsRefused(removed: Bool) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.retire(heat.entries[2]!, removed: removed)
            #expect(throws: EngineError.invalidLaneResult(lane: 2, .noCarInLane)) {
                try h.engine.accept(heat: heat.id, typed: fourTyped)
            }
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat).isEmpty)
        }
    }

    @Test func aBlankEntryForAnEmptyLaneIsFine() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1, 2, 3])
            try h.engine.accept(
                heat: heat.id, typed: typed([1: "3.1", 2: "3.2", 3: "3.3"]) + [TypedLaneResult(lane: 4)])
            #expect(try h.runs(heat).map(\.lane) == [1, 2, 3])
        }
    }

    @Test func aHeatWithNoCarLeftCannotBeAccepted() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1])
            try h.retire(heat.entries[1]!, removed: false)
            #expect(throws: EngineError.emptyHeat) { try h.engine.accept(heat: heat.id, typed: []) }
            #expect(try h.status(heat) == .staged)
        }
    }

    @Test(arguments: ["", "  ", "abc", "-3.1", "0", "0.0", "3.1.2", "1000", "3s"])
    func aBadTimeIsRefusedAndNothingChanges(text: String) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.seedPending(heat, standardTimes)
            let expected: EngineError =
                text.allSatisfy(\.isWhitespace)
                ? .invalidLaneResult(lane: 3, .missingTime) : .invalidLaneResult(lane: 3, .invalidTime)
            #expect(throws: expected) {
                try h.engine.accept(
                    heat: heat.id, typed: typed([1: "3.1", 2: "3.2", 3: text, 4: "3.4"]))
            }
            #expect(try h.status(heat) == .running)
            let runs = try h.runs(heat)
            #expect(runs.count == 4 && runs.allSatisfy { $0.acceptedAt == nil && $0.source == .timer })
        }
    }

    @Test func anOccupiedLaneLeftOutIsMissingItsTime() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            #expect(throws: EngineError.invalidLaneResult(lane: 4, .missingTime)) {
                try h.engine.accept(heat: heat.id, typed: typed([1: "3.1", 2: "3.2", 3: "3.3"]))
            }
        }
    }

    @Test(arguments: [LaneOutcome.dnf, .jumpedRail, .disabled])
    func aTimeNextToAnUnfinishedOutcomeIsRefused(outcome: LaneOutcome) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            let lanes = [
                TypedLaneResult(lane: 1, time: "3.1"), TypedLaneResult(lane: 2, time: "3.2"),
                TypedLaneResult(lane: 3, time: "3.3"),
                TypedLaneResult(lane: 4, time: "3.4", outcome: outcome),
            ]
            #expect(throws: EngineError.invalidLaneResult(lane: 4, .timeWithUnfinishedOutcome)) {
                try h.engine.accept(heat: heat.id, typed: lanes)
            }
        }
    }

    @Test func aLaneTypedTwiceOrOutsideTheTrackIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            #expect(throws: EngineError.invalidLaneResult(lane: 2, .duplicateLane)) {
                try h.engine.accept(heat: heat.id, typed: fourTyped + [TypedLaneResult(lane: 2, time: "3")])
            }
            #expect(throws: EngineError.invalidLaneResult(lane: 5, .unknownLane)) {
                try h.engine.accept(heat: heat.id, typed: fourTyped + [TypedLaneResult(lane: 5)])
            }
            #expect(throws: EngineError.invalidLaneResult(lane: 0, .unknownLane)) {
                try h.engine.accept(heat: heat.id, typed: fourTyped + [TypedLaneResult(lane: 0)])
            }
            #expect(try h.runs(heat).isEmpty)
        }
    }

    @Test func aSecondAcceptanceOfTheSameHeatIsRefused() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: .done))) {
                try h.engine.accept(heat: heat.id, typed: fourTyped)
            }
            #expect(try h.runs(heat).count == 4)
        }
    }

    @Test func acceptedTimesKeepMicrosecondPrecisionWithoutFloatingPoint() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, lanes: [1])
            try h.engine.accept(heat: heat.id, typed: typed([1: "3.000001"]))
            #expect(try h.runs(heat).map(\.timeUs) == [3_000_001])
        }
    }
}

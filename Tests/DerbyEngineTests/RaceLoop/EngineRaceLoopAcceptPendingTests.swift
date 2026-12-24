import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopAcceptPending")
struct EngineRaceLoopAcceptPendingTests {
    @Test(arguments: [HeatStatus.staged, .armed, .running])
    func theTimerResultIsAcceptedAsRecordedAndStampsAcceptedAt(status: HeatStatus) async throws {
        try await withEngine(now: at(8_000)) { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            try h.engine.acceptPending(heat: heat.id)
            let runs = try h.runs(heat)
            #expect(runs.map(\.timeUs) == [3_100_000, 3_200_000, 3_300_000, 3_400_000])
            #expect(runs.allSatisfy { $0.acceptedAt == at(8_000) && $0.source == .timer })
            #expect(try h.status(heat) == .done)
            #expect(h.engine.snapshot.racingStarted)
        }
    }

    @Test func acceptingIsOneAuditedTransactionThatSetsAcceptedAtOnEachRun() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.seedPending(heat, standardTimes)
            try h.engine.acceptPending(heat: heat.id)
            let rows = try h.auditRows(command: "accept-heat")
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.field == "accepted_at" }.count == 4)
            #expect(rows.contains { $0.entity == "heat" && $0.new == "done" })
        }
    }

    @Test func withNoPendingResultThereIsNothingToAccept() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            #expect(throws: EngineError.heatRefused(.noPendingResult)) {
                try h.engine.acceptPending(heat: heat.id)
            }
            #expect(try h.status(heat) == .armed)
        }
    }

    @Test(arguments: [HeatStatus.queued, .done, .voided])
    func aHeatNotInPlayCannotAcceptAResult(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.acceptPending(heat: heat.id)
            }
            #expect(try h.runs(heat).allSatisfy { $0.acceptedAt == nil })
        }
    }

    @Test func aLaneTheTimerLeftBlankMustBeTypedBeforeAcceptance() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.seedPending(heat, [1: 3_100_000, 2: 3_200_000, 3: nil, 4: 3_400_000])
            #expect(throws: EngineError.invalidLaneResult(lane: 3, .missingTime)) {
                try h.engine.acceptPending(heat: heat.id)
            }
            #expect(try h.status(heat) == .running)
            #expect(try h.runs(heat).allSatisfy { $0.acceptedAt == nil })
        }
    }

    @Test func aCarLaneWithNoPendingRowIsMissingItsTime() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.seedPending(heat, [1: 3_100_000, 2: 3_200_000, 3: 3_300_000])
            #expect(throws: EngineError.invalidLaneResult(lane: 4, .missingTime)) {
                try h.engine.acceptPending(heat: heat.id)
            }
        }
    }

    @Test(arguments: [true, false])
    func aPendingRowForACarWithdrawnSinceIsDroppedAndTheRestAccepted(removed: Bool) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            try h.retire(heat.entries[2]!, removed: removed)
            try h.engine.acceptPending(heat: heat.id)
            #expect(try h.runs(heat).map(\.lane) == [1, 3, 4])
            #expect(try h.runs(heat).allSatisfy { $0.acceptedAt != nil })
            #expect(try h.auditRows(command: "accept-heat").contains { $0.entity == "run" && $0.field == nil })
        }
    }

    @Test func aPendingRowForADifferentCarThanTheLaneNowHoldsIsStale() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            let other = try h.addEntry(number: 777)
            try h.store.database.write {
                try $0.execute(
                    sql: "UPDATE heat_lane SET entry_id = ? WHERE heat_id = ? AND lane = 1",
                    arguments: [other, heat.id])
            }
            #expect(throws: EngineError.invalidLaneResult(lane: 1, .stalePendingResult)) {
                try h.engine.acceptPending(heat: heat.id)
            }
        }
    }

    @Test func aResultSavedByTheTimerSurvivesAndIsAcceptedAfterABlankLaneIsTyped() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.seedPending(heat, [1: 3_100_000, 2: 3_200_000, 3: nil, 4: 3_400_000])
            try h.engine.accept(
                heat: heat.id, typed: typed([1: "3.1", 2: "3.2", 3: "3.35", 4: "3.4"]))
            #expect(try h.runs(heat).count == 4)
            #expect(try h.runs(heat).map(\.timeUs)[2] == 3_350_000)
        }
    }
}

@MainActor
@Suite("EngineRaceLoopDisplayEvents")
struct EngineRaceLoopDisplayEventTests {
    @Test(arguments: [
        ("level-3", DisplayGroup.level(LevelID(3))), ("open", .open), ("official", .allLevels),
        ("champion", .champion), ("something-else", .allLevels),
    ])
    func acceptingPublishesTheGroupTheHeatRacedIn(key: String, group: DisplayGroup) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, group: key)
            try h.engine.accept(heat: heat.id, typed: fourTyped)
            #expect(h.engine.displayEvent?.event == .accepted(raced: group))
        }
    }

    @Test func acceptingAPendingResultPublishesToo() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged, group: "open")
            try h.seedPending(heat, standardTimes)
            try h.engine.acceptPending(heat: heat.id)
            #expect(h.engine.displayEvent?.event == .accepted(raced: .open))
        }
    }

    @Test func aRefusedAcceptancePublishesNothing() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            #expect(throws: EngineError.self) {
                try h.engine.accept(heat: heat.id, typed: typed([1: "x", 2: "3", 3: "3", 4: "3"]))
            }
            #expect(h.engine.displayEvent == nil)
        }
    }

    @Test func eachPublishedEventGetsANewSerialSoRepeatsAreSeen() async throws {
        try await withEngine { h in
            let first = try h.raceHeat(.staged, sequence: 1)
            let second = try h.raceHeat(sequence: 2)
            try h.engine.accept(heat: first.id, typed: fourTyped)
            let firstSerial = try #require(h.engine.displayEvent?.serial)
            try await h.engine.stageHeat(second.id)
            try h.engine.accept(heat: second.id, typed: fourTyped)
            let last = try #require(h.engine.displayEvent)
            #expect(last.event == .accepted(raced: .level(LevelID(1))))
            #expect(last.serial > firstSerial + 1)
        }
    }
}

import DerbyCore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineRaceLoopTransitions")
struct EngineRaceLoopTransitionTests {
    @Test func stagingAQueuedHeatPlacesItAndWritesOneAuditedGroup() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat()
            let outcome = try await h.engine.stageHeat(heat.id)
            #expect(outcome == .staged)
            #expect(try h.status(heat) == .staged)
            #expect(h.snapshotStatus(heat) == .staged)
            let rows = try h.auditRows(command: "stage-heat")
            #expect(rows.map(\.entity) == ["heat"])
            #expect(rows.map(\.field) == ["status"])
            #expect(rows.map(\.old) == ["queued"])
            #expect(rows.map(\.new) == ["staged"])
        }
    }

    @Test func stagingAnotherHeatReturnsTheStagedOneToQueuedInTheSameGroup() async throws {
        try await withEngine { h in
            let first = try h.raceHeat(.staged, sequence: 1)
            let second = try h.raceHeat(sequence: 2)
            try await h.engine.stageHeat(second.id)
            #expect(try h.status(first) == .queued)
            #expect(try h.status(second) == .staged)
            let rows = try h.auditRows(command: "stage-heat")
            #expect(rows.count == 2)
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func nothingCanBeStagedWhileAHeatIsArmedOrRunning(busy: HeatStatus) async throws {
        try await withEngine { h in
            let other = try h.raceHeat(busy, sequence: 1)
            let next = try h.raceHeat(sequence: 2)
            let before = try h.auditRows().count
            await #expect(throws: EngineError.heatRefused(.anotherHeatInProgress(other.id))) {
                try await h.engine.stageHeat(next.id)
            }
            #expect(try h.status(next) == .queued)
            #expect(try h.status(other) == busy)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { $0 != .queued })
    func onlyAQueuedHeatCanBeStaged(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            await #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try await h.engine.stageHeat(heat.id)
            }
            #expect(try h.status(heat) == status)
        }
    }

    @Test func anUnknownHeatCannotBeStaged() async throws {
        try await withEngine { h in
            await #expect(throws: EngineError.heatNotFound(99)) { try await h.engine.stageHeat(99) }
        }
    }

    @Test func unstagingReturnsAStagedHeatToQueuedAndKeepsItsPendingResult() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.staged)
            try h.seedPending(heat, standardTimes)
            try h.engine.unstage(heat: heat.id)
            #expect(try h.status(heat) == .queued)
            #expect(try h.runs(heat).count == 4)
            #expect(try h.auditRows(command: "unstage-heat").map(\.new) == ["queued"])
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { $0 != .staged })
    func onlyAStagedHeatCanBeUnstaged(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.unstage(heat: heat.id)
            }
            #expect(try h.status(heat) == status)
        }
    }

    @Test func disarmingReturnsAnArmedHeatToStaged() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            try h.engine.disarm(heat: heat.id)
            #expect(try h.status(heat) == .staged)
            #expect(try h.auditRows(command: "disarm-heat").map(\.new) == ["staged"])
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { $0 != .armed })
    func onlyAnArmedHeatCanBeDisarmed(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.disarm(heat: heat.id)
            }
            #expect(try h.status(heat) == status)
        }
    }

    @Test(arguments: [HeatStatus.armed, .running])
    func abortingReturnsTheHeatToStagedAndDropsItsPendingResult(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, standardTimes)
            try h.engine.abort(heat: heat.id)
            #expect(try h.status(heat) == .staged)
            #expect(try h.runs(heat).isEmpty)
            let rows = try h.auditRows(command: "abort-heat")
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "run" }.count == 4)
            #expect(rows.contains { $0.entity == "heat" && $0.new == "staged" })
        }
    }

    @Test func abortingKeepsEveryAcceptedRun() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.running)
            try h.addRun(entryID: heat.entries[1]!, heat: Int64(heat.id), attempt: 1, accepted: true)
            try h.seedPending(heat, [2: 3_200_000])
            try h.engine.abort(heat: heat.id)
            #expect(try h.runs(heat).map(\.lane) == [1])
        }
    }

    @Test(arguments: HeatStatus.allCases.filter { ![.armed, .running].contains($0) })
    func onlyAnArmedOrRunningHeatCanBeAborted(status: HeatStatus) async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(status)
            try h.seedPending(heat, [1: 3_100_000])
            #expect(throws: EngineError.heatRefused(.illegalTransition(from: status))) {
                try h.engine.abort(heat: heat.id)
            }
            #expect(try h.status(heat) == status)
            #expect(try h.runs(heat).count == 1)
        }
    }

    @Test func commandsOnAnUnknownHeatAreRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.heatNotFound(7)) { try h.engine.unstage(heat: 7) }
            #expect(throws: EngineError.heatNotFound(7)) { try h.engine.disarm(heat: 7) }
            #expect(throws: EngineError.heatNotFound(7)) { try h.engine.abort(heat: 7) }
            #expect(throws: EngineError.heatNotFound(7)) { try h.engine.discardPending(heat: 7) }
            #expect(throws: EngineError.heatNotFound(7)) { try h.engine.acceptPending(heat: 7) }
            #expect(throws: EngineError.heatNotFound(7)) {
                try h.engine.accept(heat: 7, typed: fourTyped)
            }
        }
    }

    @Test func stagingAndUnstagingPublishDisplayEventsInOrder() async throws {
        try await withEngine { h in
            #expect(h.engine.displayEvent == nil)
            let heat = try h.raceHeat()
            try await h.engine.stageHeat(heat.id)
            #expect(h.engine.displayEvent?.event == .staged)
            let first = h.engine.displayEvent?.serial
            try h.engine.unstage(heat: heat.id)
            #expect(h.engine.displayEvent?.event == .unstaged)
            #expect((h.engine.displayEvent?.serial ?? 0) > (first ?? 0))
        }
    }

    @Test func aRefusedCommandPublishesNothing() async throws {
        try await withEngine { h in
            let heat = try h.raceHeat(.armed)
            let other = try h.raceHeat(sequence: 2)
            _ = try? await h.engine.stageHeat(other.id)
            #expect(throws: EngineError.self) { try h.engine.unstage(heat: heat.id) }
            #expect(h.engine.displayEvent == nil)
        }
    }
}

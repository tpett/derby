import DerbyCore
import DerbyStore
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineCorrectionsEditRun")
struct EngineCorrectionsEditRunTests {
    @Test func aTimeIsEditedInPlaceAndKeepsItsAcceptanceTime() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(acceptedAt: 77)
            let before = try h.runs(heat)
            try h.engine.editRun(heat: heat.id, lane: 2, time: "3.5", outcome: .finished)
            let after = try h.runs(heat)
            #expect(after.map(\.id) == before.map(\.id))
            #expect(after.map(\.acceptedAt) == before.map(\.acceptedAt))
            #expect(after[1].timeUs == 3_500_000)
            #expect(after.filter { $0.lane != 2 } == before.filter { $0.lane != 2 })
            #expect(try h.status(heat) == .done)
        }
    }

    @Test func theAuditRowsHoldTheValuesBeforeAndAfter() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let start = try h.auditRows().count
            try h.engine.editRun(heat: heat.id, lane: 3, time: "2.987654", outcome: .finished)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(rows.map(\.command) == ["edit-run"])
            #expect(rows.map(\.entity) == ["run"])
            #expect(rows.map(\.field) == ["time_us"])
            #expect(rows.map(\.old) == ["3300000"])
            #expect(rows.map(\.new) == ["2987654"])
        }
    }

    @Test func anOutcomeEditClearsTheTimeAndAuditsBothFields() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let start = try h.auditRows().count
            try h.engine.editRun(heat: heat.id, lane: 1, time: "", outcome: .dnf)
            let run = try #require(try h.runs(heat).first { $0.lane == 1 })
            #expect(run.outcome == .dnf)
            #expect(run.timeUs == nil)
            let rows = Array(try h.auditRows().dropFirst(start))
            #expect(Set(rows.map(\.field)) == ["time_us", "outcome"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            let outcome = try #require(rows.first { $0.field == "outcome" })
            #expect(outcome.old == "finished")
            #expect(outcome.new == "dnf")
        }
    }

    @Test func anUnfinishedCarCanBeGivenATime() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(results: [4: .jumped])
            try h.engine.editRun(heat: heat.id, lane: 4, time: "3.4", outcome: .finished)
            let run = try #require(try h.runs(heat).first { $0.lane == 4 })
            #expect(run.timeUs == 3_400_000)
            #expect(run.outcome == .finished)
        }
    }

    @Test func theCountingRunFollowsTheEdit() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            try h.engine.editRun(heat: heat.id, lane: 1, time: "9.999999", outcome: .finished)
            let key = CountingKey(entry: EntryID(heat.entries[1]!), stage: .main, lane: 1)
            #expect(try h.countingRuns()[key]?.timeUs == 9_999_999)
        }
    }

    @Test(arguments: [
        ("", LaneOutcome.finished, LaneResultFault.missingTime),
        ("abc", .finished, .invalidTime),
        ("1000", .finished, .invalidTime),
        ("3.1", .dnf, .timeWithUnfinishedOutcome),
        ("3.1", .jumpedRail, .timeWithUnfinishedOutcome),
        ("3.1", .disabled, .timeWithUnfinishedOutcome),
    ])
    func anInvalidEditWritesNothing(time: String, outcome: LaneOutcome, fault: LaneResultFault)
        async throws
    {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let runs = try h.runs(heat)
            let audit = try h.auditRows().count
            #expect(throws: EngineError.invalidLaneResult(lane: 2, fault)) {
                try h.engine.editRun(heat: heat.id, lane: 2, time: time, outcome: outcome)
            }
            #expect(try h.runs(heat) == runs)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aPendingResultIsNotEditedHere() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.staged, acceptedAt: nil)
            #expect(throws: EngineError.runNotFound(heat: heat.id, lane: 1)) {
                try h.engine.editRun(heat: heat.id, lane: 1, time: "3", outcome: .finished)
            }
        }
    }

    @Test func aLaneWithoutARunAndAnUnknownHeatAreRefused() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(lanes: [1, 2])
            #expect(throws: EngineError.runNotFound(heat: heat.id, lane: 3)) {
                try h.engine.editRun(heat: heat.id, lane: 3, time: "3", outcome: .finished)
            }
            #expect(throws: EngineError.heatNotFound(999)) {
                try h.engine.editRun(heat: 999, lane: 1, time: "3", outcome: .finished)
            }
        }
    }

    @Test func aVoidedHeatsAndARemovedCarsRunsCanStillBeCorrected() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(.voided)
            try h.engine.remove(EntryID(heat.entries[2]!), reason: nil)
            try h.engine.editRun(heat: heat.id, lane: 2, time: "4", outcome: .finished)
            #expect(try h.runs(heat).first { $0.lane == 2 }?.timeUs == 4_000_000)
            #expect(try h.status(heat) == .voided)
        }
    }

    @Test func aRunOffHeatCanBeCorrectedAndStaysOutOfTheMainRuns() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat(stage: .runoff, counts: false)
            try h.engine.editRun(heat: heat.id, lane: 1, time: "5", outcome: .finished)
            #expect(try h.countingRuns().isEmpty)
            #expect(try h.runs(heat).first { $0.lane == 1 }?.timeUs == 5_000_000)
        }
    }

    @Test func anEditThatChangesNothingWritesNothing() async throws {
        try await withEngine { h in
            let heat = try h.seedHeat()
            let audit = try h.auditRows().count
            try h.engine.editRun(heat: heat.id, lane: 1, time: "3.1", outcome: .finished)
            #expect(try h.auditRows().count == audit)
        }
    }
}

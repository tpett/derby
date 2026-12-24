import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineRosterCheckInTests {
    @Test func checkingInMarksThePresentCarWithOneAuditRow() async throws {
        try await withEngine(now: at(900)) { h in
            let id = try h.addEntry(number: 1)
            try h.engine.setCheckedIn(EntryID(id), true)
            #expect(try h.entry(id).checkedIn)
            let rows = try h.rows("set-checked-in")
            #expect(rows.count == 1)
            #expect(rows[0].field == "checked_in")
            #expect(rows[0].old == "0")
            #expect(rows[0].new == "1")
            #expect(rows[0].entityID == id)
            #expect(rows[0].at == at(900))
        }
    }

    @Test func checkingInAgainWritesNothing() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.setCheckedIn(EntryID(id), true)
            let before = try h.auditRows().count
            try h.engine.setCheckedIn(EntryID(id), true)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func undoingACheckInKeepsTheWeightAndInspection() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.weigh(id, text: "4.5")
            try h.engine.inspect(id, .passed)
            try h.engine.setCheckedIn(id, false)
            let entry = try h.entry(id.rawValue)
            #expect(entry.checkedIn == false)
            #expect(entry.weight == Weight(hundredths: 450))
            #expect(entry.inspection == .passed)
        }
    }

    @Test(arguments: [
        ("5", 500), ("5.0", 500), ("4.07", 407), ("5.009", 500), ("0", 0), (" 4.5 ", 450),
    ]) func weighingParsesThroughWeight(text: String, hundredths: Int) async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.weigh(EntryID(id), text: text)
            #expect(try h.entry(id).weight == Weight(hundredths: hundredths))
        }
    }

    @Test(arguments: ["", "abc", "-1", "1.2.3", "4,5", "99999999999999999999"])
    func unparseableWeightIsRefusedAndWritesNothing(text: String) async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            let before = try h.auditRows().count
            #expect(throws: EngineError.invalidWeight) {
                try h.engine.weigh(EntryID(id), text: text)
            }
            #expect(try h.entry(id).weight == nil)
            #expect(try h.entry(id).checkedIn == false)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func weighingMarksTheCarPresentInTheSameGroup() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.weigh(EntryID(id), text: "4.5")
            let rows = try h.rows("weigh-entry")
            #expect(Set(rows.compactMap(\.field)) == ["weight", "checked_in"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            let weight = rows.first { $0.field == "weight" }
            #expect(weight?.old == nil)
            #expect(weight?.new == "450")
            #expect(try h.entry(id).checkedIn)
        }
    }

    @Test func reweighingARecordedCarLogsOldAndNewWeight() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.weigh(id, text: "4.5")
            try h.engine.weigh(id, text: "4.25")
            let rows = try h.rows("weigh-entry").filter { $0.field == "weight" }
            #expect(rows.map(\.new) == ["450", "425"])
            #expect(rows.last?.old == "450")
        }
    }

    @Test func weighingTheSameValueAgainWritesNothing() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.weigh(id, text: "4.5")
            let before = try h.auditRows().count
            try h.engine.weigh(id, text: "4.50")
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func overTheLimitStillSavesAndTheOverrideIsLogged() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.weigh(id, text: "5.01")
            #expect(try h.entry(id.rawValue).weight == Weight(hundredths: 501))
            let weight = try h.rows("weigh-entry").first { $0.field == "weight" }
            #expect(weight?.reason == "over limit")
            let limit = h.engine.snapshot.settings.weightLimit
            let chip = Entry(
                id: id, racerName: "", carName: "", carNumber: 1, levelID: LevelID(1),
                class: .official, bodyType: .wood, checkedIn: true, weight: Weight(hundredths: 501)
            ).statusChip(weightLimit: limit)
            #expect(chip == .overLimit)
        }
    }

    @Test(arguments: ["5.00", "5.009", "4.99"]) func atOrUnderTheLimitLogsNoOverride(
        text: String
    ) async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.weigh(EntryID(id), text: text)
            #expect(try h.rows("weigh-entry").allSatisfy { $0.reason == nil })
        }
    }

    @Test func theLimitComesFromTheStoredSettings() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.weightLimit = Weight(hundredths: 300) }
            let id = try h.addEntry(number: 1)
            try h.engine.weigh(EntryID(id), text: "3.01")
            #expect(try h.rows("weigh-entry").first { $0.field == "weight" }?.reason == "over limit")
        }
    }

    @Test(arguments: [Inspection.passed, .failed]) func inspectingRecordsTheResultAndMarksThePresent(
        result: Inspection
    ) async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            try h.engine.inspect(EntryID(id), result)
            #expect(try h.entry(id).inspection == result)
            #expect(try h.entry(id).checkedIn)
            let rows = try h.rows("inspect-entry")
            #expect(rows.first { $0.field == "inspection" }?.new == result.rawValue)
            #expect(rows.first { $0.field == "inspection" }?.old == "none")
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func inspectingNoneClearsAnEarlierResult() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.inspect(id, .failed)
            try h.engine.inspect(id, .none)
            #expect(try h.entry(id.rawValue).inspection == Inspection.none)
        }
    }

    @Test func inspectingAPresentCarWithTheSameResultWritesNothing() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.inspect(id, .passed)
            let before = try h.auditRows().count
            try h.engine.inspect(id, .passed)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func weighAndInspectRefuseUnknownAndRemovedCars() async throws {
        try await withEngine { h in
            let removed = EntryID(try h.addEntry(number: 1, removed: true))
            #expect(throws: EngineError.entryNotFound(EntryID(99))) {
                try h.engine.weigh(EntryID(99), text: "4")
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.weigh(removed, text: "4")
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.inspect(removed, .passed)
            }
            #expect(throws: EngineError.entryRemoved(removed)) {
                try h.engine.setCheckedIn(removed, true)
            }
        }
    }

    @Test func aWeighedPassedCarBecomesReadyAndFailingInspectionIsAFailedChip() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.weigh(id, text: "4.9")
            try h.engine.inspect(id, .failed)
            let record = try h.entry(id.rawValue)
            let entry = Entry(
                id: id, racerName: "", carName: "", carNumber: 1, levelID: LevelID(1),
                class: .official, bodyType: .wood, checkedIn: record.checkedIn,
                weight: record.weight, inspection: record.inspection)
            #expect(entry.statusChip(weightLimit: h.engine.snapshot.settings.weightLimit) == .failedInspection)
        }
    }

    @Test func settingTheOverrideLogsItsReason() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.setOverrideReady(id, true, reason: "Race Judge ruled")
            #expect(try h.entry(id.rawValue).overrideReady)
            let rows = try h.rows("set-override-ready")
            #expect(rows.count == 1)
            #expect(rows[0].field == "override_ready")
            #expect(rows[0].old == "0")
            #expect(rows[0].new == "1")
            #expect(rows[0].reason == "Race Judge ruled")
        }
    }

    @Test func clearingTheOverrideIsLoggedToo() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.setOverrideReady(id, true, reason: "ruled")
            try h.engine.setOverrideReady(id, false, reason: "ruling withdrawn")
            #expect(try h.entry(id.rawValue).overrideReady == false)
            #expect(try h.rows("set-override-ready").last?.new == "0")
        }
    }

    @Test func anOverrideNeedsAReason() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            for reason in ["", "  "] {
                #expect(throws: EngineError.overrideReasonRequired) {
                    try h.engine.setOverrideReady(id, true, reason: reason)
                }
            }
            #expect(try h.entry(id.rawValue).overrideReady == false)
        }
    }
}

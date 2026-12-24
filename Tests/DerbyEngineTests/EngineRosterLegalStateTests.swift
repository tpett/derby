import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

enum RosterStateKind: CaseIterable, CustomTestStringConvertible {
    case withdrawn, open, openWithdrawn
    var testDescription: String { "\(self)" }

    @MainActor
    func seed(_ h: EngineHarness, number: Int) throws -> EntryID {
        let id =
            switch self {
            case .withdrawn: try h.addEntry(number: number, withdrawn: true)
            case .open: try h.addEntry(number: number, class: .open)
            case .openWithdrawn: try h.addEntry(number: number, class: .open, withdrawn: true)
            }
        return EntryID(id)
    }
}

@MainActor
struct EngineRosterLegalStateTests {
    @Test(arguments: RosterStateKind.allCases) func weighingAndInspectingWork(kind: RosterStateKind) async throws {
        try await withEngine { h in
            let id = try kind.seed(h, number: 1)
            try h.engine.weigh(id, text: "4.5")
            try h.engine.inspect(id, .passed)
            let entry = try h.entry(id.rawValue)
            #expect(entry.weight == Weight(hundredths: 450))
            #expect(entry.inspection == .passed)
            #expect(entry.checkedIn)
        }
    }

    @Test(arguments: RosterStateKind.allCases) func checkingInAndOverridingWork(kind: RosterStateKind) async throws {
        try await withEngine { h in
            let id = try kind.seed(h, number: 1)
            try h.engine.setCheckedIn(id, true)
            try h.engine.setOverrideReady(id, true, reason: "ruled")
            let entry = try h.entry(id.rawValue)
            #expect(entry.checkedIn)
            #expect(entry.overrideReady)
        }
    }

    @Test(arguments: RosterStateKind.allCases) func movingToOpenIsLegalOrANoOp(kind: RosterStateKind) async throws {
        try await withEngine { h in
            let id = try kind.seed(h, number: 1)
            let before = try h.auditRows().count
            try h.engine.moveToOpen(id)
            #expect(try h.entry(id.rawValue).class == .open)
            let isOpen = kind != .withdrawn
            #expect(try h.auditRows().count == before + (isOpen ? 0 : 1))
        }
    }

    @Test func anOverrideOnARemovedCarIsRefused() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1, removed: true))
            #expect(throws: EngineError.entryRemoved(id)) {
                try h.engine.setOverrideReady(id, true, reason: "ruled")
            }
            #expect(try h.entry(id.rawValue).overrideReady == false)
        }
    }

    @Test func repeatingTheSameOverrideWritesNothing() async throws {
        try await withEngine { h in
            let id = EntryID(try h.addEntry(number: 1))
            try h.engine.setOverrideReady(id, true, reason: "ruled")
            let before = try h.auditRows().count
            try h.engine.setOverrideReady(id, true, reason: "ruled again")
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func withdrawReinstateAndRemoveKeepLanesAndRunContents() async throws {
        try await withEngine { h in
            let id = try h.addEntry(number: 1)
            let other = try h.addEntry(number: 2)
            try h.store.perform("seed-heat", at: at(1)) { tx in
                var heat = HeatRecord(
                    stage: .main, groupKey: "1", sequence: 1, kind: .scheduled, counts: true,
                    status: .done, scheduleID: nil)
                let heatID = try tx.insert(&heat)
                var a = HeatLaneRecord(heatID: heatID, lane: 1, entryID: id)
                var b = HeatLaneRecord(heatID: heatID, lane: 2, entryID: other)
                try tx.insert(&a)
                try tx.insert(&b)
                var run = RunRecord(
                    heatID: heatID, attempt: 1, lane: 1, entryID: id, timeUs: 3_210_000,
                    outcome: .finished, source: .manual, acceptedAt: at(3))
                try tx.insert(&run)
            }
            let lanes = try h.laneEntries()
            let runs = try h.runRows()
            try h.engine.withdraw(EntryID(id))
            #expect(try h.laneEntries() == lanes)
            #expect(try h.runRows() == runs)
            try h.engine.reinstate(EntryID(id))
            #expect(try h.laneEntries() == lanes)
            #expect(try h.runRows() == runs)
            try h.engine.remove(EntryID(id), reason: nil)
            #expect(try h.laneEntries() == lanes)
            #expect(try h.runRows() == runs)
        }
    }
}

extension EngineHarness {
    func runRows() throws -> [Row] {
        try store.database.read { try Row.fetchAll($0, sql: "SELECT * FROM run ORDER BY id") }
    }
}

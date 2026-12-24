import DerbyCore
import Foundation
import Testing

@testable import DerbyStore

struct EngineQueriesTests {
    private func addEntry(
        _ store: EventStore, number: Int, level: Int64?, class racerClass: RacerClass = .official,
        removed: Bool = false, withdrawn: Bool = false
    ) throws -> Int64 {
        try store.perform("seed", at: at(1)) { tx in
            var entry = EntryRecord(
                racerName: "R\(number)", carName: "C\(number)", carNumber: number,
                levelID: level.map(LevelID.init), class: racerClass, bodyType: .wood)
            entry.removedAt = removed ? at(2) : nil
            entry.withdrawnAt = withdrawn ? at(2) : nil
            return try tx.insert(&entry)
        }
    }

    private func addRun(_ store: EventStore, entry: Int64, accepted: Bool) throws {
        try store.perform("seed", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "all", sequence: 1, kind: .scheduled, counts: true,
                status: .done, scheduleID: nil)
            let heatID = try tx.insert(&heat)
            var run = RunRecord(
                heatID: heatID, attempt: 1, lane: 1, entryID: entry, timeUs: 1,
                outcome: .finished, source: .manual, acceptedAt: accepted ? at(3) : nil)
            try tx.insert(&run)
        }
    }

    @Test func levelCountSkipsRemovedCarsOtherLevelsAndOpenCars() throws {
        try withStore { store in
            _ = try addEntry(store, number: 1, level: 1)
            _ = try addEntry(store, number: 2, level: 1, withdrawn: true)
            _ = try addEntry(store, number: 3, level: 1, removed: true)
            _ = try addEntry(store, number: 4, level: 2)
            _ = try addEntry(store, number: 5, level: nil, class: .open)
            let counts = try store.perform("read", at: at(1)) { tx in
                (
                    try tx.activeEntryCount(level: LevelID(1)), try tx.activeEntryCount(level: LevelID(2)),
                    try tx.activeEntryCount(level: LevelID(3))
                )
            }
            #expect(counts == (2, 1, 0))
        }
    }

    @Test func openCountSkipsRemovedAndOfficialCars() throws {
        try withStore { store in
            _ = try addEntry(store, number: 1, level: nil, class: .open)
            _ = try addEntry(store, number: 2, level: nil, class: .open, withdrawn: true)
            _ = try addEntry(store, number: 3, level: nil, class: .open, removed: true)
            _ = try addEntry(store, number: 4, level: 1)
            let count = try store.perform("read", at: at(1)) { try $0.activeOpenEntryCount() }
            #expect(count == 2)
        }
    }

    @Test func acceptedRunExistsOnlyForAcceptedRuns() throws {
        try withStore { store in
            let entry = try addEntry(store, number: 1, level: 1)
            let none = try store.perform("read", at: at(1)) { try $0.hasAcceptedRun() }
            #expect(none == false)
            try addRun(store, entry: entry, accepted: false)
            let pending = try store.perform("read", at: at(1)) { try $0.hasAcceptedRun() }
            #expect(pending == false)
            try addRun(store, entry: entry, accepted: true)
            let accepted = try store.perform("read", at: at(1)) { try $0.hasAcceptedRun() }
            #expect(accepted == true)
        }
    }

    @Test func engineStateBundlesTheEventRowsAndRacingFlag() throws {
        try withStore { store in
            let fresh = try store.loadEngineState()
            #expect(fresh.event.troopLine == EventStore.defaultTroopLine)
            #expect(fresh.settings.settings == Settings())
            #expect(fresh.display.scene == "welcome")
            #expect(fresh.levels.map(\.name) == Level.defaults.map(\.name))
            #expect(fresh.hasAcceptedRun == false)

            let entry = try addEntry(store, number: 1, level: 1)
            try addRun(store, entry: entry, accepted: true)
            #expect(try store.loadEngineState().hasAcceptedRun == true)
        }
    }

    @Test func transactionReadersReturnTheStoredRows() throws {
        try withStore { store in
            let rows = try store.perform("read", at: at(1)) { tx in
                (
                    try tx.eventRecord(), try tx.settingsRecord(), try tx.levelRecord(id: LevelID(2)),
                    try tx.levelRecord(id: LevelID(99))
                )
            }
            #expect(rows.0.troopLine == EventStore.defaultTroopLine)
            #expect(rows.1.settings == Settings())
            #expect(rows.2?.name == Level.defaults[1].name)
            #expect(rows.3 == nil)
        }
    }
}

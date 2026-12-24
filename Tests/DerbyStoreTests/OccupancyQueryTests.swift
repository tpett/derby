import DerbyCore
import Foundation
import Testing

@testable import DerbyStore

struct OccupancyQueryTests {
    private func addEntry(
        _ store: EventStore, number: Int, level: Int64?, class racerClass: RacerClass = .official,
        removed: Bool = false, withdrawn: Bool = false
    ) throws {
        try store.perform("seed", at: at(1)) { tx in
            var entry = EntryRecord(
                racerName: "R\(number)", carName: "C\(number)", carNumber: number,
                levelID: level.map(LevelID.init), class: racerClass, bodyType: .wood)
            entry.removedAt = removed ? at(2) : nil
            entry.withdrawnAt = withdrawn ? at(2) : nil
            try tx.insert(&entry)
        }
    }

    @Test func aFreshEventHasNoOccupiedGroups() throws {
        try withStore { store in
            let state = try store.loadEngineState()
            #expect(state.levelEntryCounts.isEmpty)
            #expect(state.openEntryCount == 0)
        }
    }

    @Test func countsActiveCarsPerLevelAndOpenSeparately() throws {
        try withStore { store in
            try addEntry(store, number: 1, level: 1)
            try addEntry(store, number: 2, level: 1, withdrawn: true)
            try addEntry(store, number: 3, level: 1, removed: true)
            try addEntry(store, number: 4, level: 2)
            try addEntry(store, number: 5, level: nil, class: .open)
            try addEntry(store, number: 6, level: nil, class: .open)
            try addEntry(store, number: 7, level: nil, class: .open, removed: true)
            let state = try store.loadEngineState()
            #expect(state.levelEntryCounts == [1: 2, 2: 1])
            #expect(state.openEntryCount == 2)
        }
    }
}

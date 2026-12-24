import DerbyCore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct OccupancySnapshotTests {
    @Test func startsEmpty() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.levelCarCounts.isEmpty)
            #expect(h.engine.snapshot.openClassCarCount == 0)
        }
    }

    @Test func publishesCountsOnceACommandReloadsTheSnapshot() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, level: 1)
            try h.addEntry(number: 2, level: 1)
            try h.addEntry(number: 3, level: 3, withdrawn: true)
            try h.addEntry(number: 4, level: 2, removed: true)
            try h.addEntry(number: 5, class: .open)
            try h.engine.setTitle("Reload")
            #expect(h.engine.snapshot.levelCarCounts == [LevelID(1): 2, LevelID(3): 1])
            #expect(h.engine.snapshot.openClassCarCount == 1)
        }
    }
}

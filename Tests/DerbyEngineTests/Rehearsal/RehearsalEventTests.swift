import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct RehearsalEventTests {
    private let seed: UInt64 = 2027

    @Test func fillsAFreshEventWithTwentyFourCarsAndOneUnnumbered() async throws {
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed)
            let roster = h.engine.snapshot.roster
            #expect(roster.count == 24)
            #expect(roster.filter { $0.carNumber == nil }.count == 1)
            #expect(Set(roster.compactMap(\.carNumber)).count == 23)
            #expect(try h.rows("assign-numbers").count == 3)
        }
    }

    @Test func leavesEveryCheckInStatusForTheOperatorToMeet() async throws {
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed)
            let limit = h.engine.snapshot.settings.weightLimit
            let chips = Dictionary(
                grouping: h.engine.snapshot.roster, by: { $0.statusChip(weightLimit: limit) })
            #expect(chips[.ready]?.count == 20)
            #expect(chips[.overLimit]?.count == 1)
            #expect(chips[.notHere]?.count == 1)
            #expect(chips[.needsInspection]?.count == 1)
            #expect(chips[.failedInspection]?.count == 1)
            #expect(h.engine.snapshot.roster.filter { $0.class == .open }.count == 4)
        }
    }

    @Test func theFilledEventBuildsAScheduleThatLeavesOutTheThreeUnreadyCars() async throws {
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed)
            #expect(try h.engine.previewSchedule().excluded.count == 3)
            #expect(try h.engine.buildSchedule(seed: 1).totalHeats == 21)
        }
    }

    @Test func marksTheEventAsARehearsal() async throws {
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed)
            #expect(h.engine.snapshot.event.title == RehearsalEvent.title)
            #expect(h.engine.snapshot.event.troopLine == RehearsalEvent.troopLine)
        }
    }

    @Test func refusesAnEventThatAlreadyHasCars() async throws {
        try await withEngine { h in
            try h.addEntry(number: 7)
            try h.engine.reload()
            #expect(throws: EngineError.rehearsalNeedsEmptyEvent) {
                try RehearsalEvent.fill(h.engine, seed: seed)
            }
            #expect(try h.entryCount() == 1)
        }
    }

    @Test func refusesAnEventWithADisabledLevelBeforeWritingAnything() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            let before = try h.auditRows().count
            #expect(throws: EngineError.rehearsalNeedsEveryLevel) {
                try RehearsalEvent.fill(h.engine, seed: seed)
            }
            #expect(try h.entryCount() == 0)
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func refusesToFillTheSameEventTwice() async throws {
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed)
            #expect(throws: EngineError.rehearsalNeedsEmptyEvent) {
                try RehearsalEvent.fill(h.engine, seed: seed)
            }
            #expect(try h.entryCount() == 24)
        }
    }

    @Test func aSeedGivesTheSameRosterEveryTime() async throws {
        var rosters: [[Entry]] = []
        for _ in 0..<2 {
            try await withEngine { h in
                try RehearsalEvent.fill(h.engine, seed: seed)
                rosters.append(h.engine.snapshot.roster)
            }
        }
        #expect(rosters[0] == rosters[1])
        try await withEngine { h in
            try RehearsalEvent.fill(h.engine, seed: seed + 1)
            #expect(h.engine.snapshot.roster != rosters[0])
        }
    }

    @Test func createWritesAPackageThatOpensWithTheRoster() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-rehearsal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let folder = parent.appendingPathComponent("Rehearsal.derby")

        try RehearsalEvent.create(at: folder, seed: seed)

        let loose = folder.appendingPathComponent("event.sqlite-wal")
        let walBytes = (try? loose.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        #expect(walBytes == 0)
        let store = try EventStore.open(at: folder)
        defer { try? store.close() }
        let engine = try RaceEngine(store: store)
        #expect(engine.snapshot.roster.count == 24)
        #expect(engine.snapshot.event.title == RehearsalEvent.title)
        #expect(throws: EventStoreError.alreadyExists(folder)) {
            try RehearsalEvent.create(at: folder, seed: seed)
        }
    }
}

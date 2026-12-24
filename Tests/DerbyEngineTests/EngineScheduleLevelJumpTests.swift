import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
private func raced(_ h: EngineHarness) throws {
    try h.engine.updateSettings { $0.grouping = .separate }
    try h.addReadyCars(4, level: 1)
    try h.addReadyCars(4, level: 4)
    try h.engine.buildSchedule(seed: 1)
}

@MainActor
private func order(_ h: EngineHarness) -> [Int64] {
    h.engine.snapshot.levels.sorted { $0.sortOrder < $1.sortOrder }.compactMap { $0.id?.rawValue }
}

@MainActor
struct EngineScheduleLevelJumpTests {
    @Test func movingUpLandsDirectlyBeforeTheNearestLevelWithHeats() async throws {
        try await withEngine { h in
            try raced(h)
            try h.engine.moveLevel(LevelID(4), direction: .up)
            #expect(order(h) == [4, 1, 2, 3, 5])
            let groups = try h.storedHeats().map(\.group)
            #expect(groups == Array(repeating: "level-4", count: 4) + Array(repeating: "level-1", count: 4))
            #expect(try h.storedHeats().map(\.sequence) == Array(1...8))
        }
    }

    @Test func movingDownLandsDirectlyAfterTheNearestLevelWithHeats() async throws {
        try await withEngine { h in
            try raced(h)
            try h.engine.moveLevel(LevelID(1), direction: .down)
            #expect(order(h) == [2, 3, 4, 1, 5])
            let groups = try h.storedHeats().map(\.group)
            #expect(groups == Array(repeating: "level-4", count: 4) + Array(repeating: "level-1", count: 4))
        }
    }

    @Test func aMoveIsOneAuditGroup() async throws {
        try await withEngine { h in
            try raced(h)
            let before = try h.auditRows().count
            try h.engine.moveLevel(LevelID(4), direction: .up)
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["move-level"])
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func withNoLevelWithHeatsInThatDirectionNothingChanges() async throws {
        try await withEngine { h in
            try raced(h)
            let levels = h.engine.snapshot.levels
            let audit = try h.auditRows().count
            try h.engine.moveLevel(LevelID(1), direction: .up)
            try h.engine.moveLevel(LevelID(4), direction: .down)
            #expect(h.engine.snapshot.levels == levels)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func heatsAlreadyRacedKeepTheirPlace() async throws {
        try await withEngine { h in
            try raced(h)
            let before = try h.storedHeats()
            try h.acceptHeat(before[0].id)
            try h.engine.moveLevel(LevelID(4), direction: .up)
            let after = try h.storedHeats()
            #expect(after[0].id == before[0].id)
            #expect(after.map(\.sequence) == Array(1...8))
        }
    }

    @Test func aTurnedOffLevelCannotBeMovedAndUnknownIsRefused() async throws {
        try await withEngine { h in
            try raced(h)
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            #expect(throws: EngineError.levelDisabled(LevelID(2))) {
                try h.engine.moveLevel(LevelID(2), direction: .up)
            }
            #expect(throws: EngineError.levelNotFound(LevelID(99))) {
                try h.engine.moveLevel(LevelID(99), direction: .up)
            }
        }
    }

    @Test func aFailureWhileResequencingRollsTheWholeMoveBack() async throws {
        try await withEngine { h in
            try raced(h)
            try h.store.database.write {
                try $0.execute(
                    sql: """
                        CREATE TRIGGER refuse_resequence BEFORE UPDATE OF sequence ON heat
                        BEGIN SELECT RAISE(ABORT, 'refused'); END
                        """)
            }
            let levels = h.engine.snapshot.levels
            let heats = try h.storedHeats()
            let audit = try h.auditRows().count
            #expect(throws: (any Error).self) {
                try h.engine.moveLevel(LevelID(4), direction: .up)
            }
            #expect(h.engine.snapshot.levels == levels)
            #expect(try h.storedHeats() == heats)
            #expect(try h.auditRows().count == audit)
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
private func separateEvent(_ h: EngineHarness) throws {
    try h.engine.updateSettings { $0.grouping = .separate }
    try h.addReadyCars(4, level: 1)
    try h.addReadyCars(4, level: 2)
    try h.addReadyCars(4, level: 3)
}

@MainActor
struct EngineScheduleLevelOrderTests {
    @Test func movingALevelDownSwapsItWithTheNextRacingLevel() async throws {
        try await withEngine { h in
            try h.engine.moveLevel(LevelID(1), .down)
            let order = h.engine.snapshot.levels.sorted { $0.sortOrder < $1.sortOrder }.compactMap(\.id)
            #expect(order == [2, 1, 3, 4, 5].map(LevelID.init))
        }
    }

    @Test func movingALevelUpSwapsItWithThePreviousOne() async throws {
        try await withEngine { h in
            try h.engine.moveLevel(LevelID(3), .up)
            let order = h.engine.snapshot.levels.sorted { $0.sortOrder < $1.sortOrder }.compactMap(\.id)
            #expect(order == [1, 3, 2, 4, 5].map(LevelID.init))
        }
    }

    @Test func movingPastTheEndsChangesNothing() async throws {
        try await withEngine { h in
            let audit = try h.auditRows().count
            let levels = h.engine.snapshot.levels
            try h.engine.moveLevel(LevelID(1), .up)
            try h.engine.moveLevel(LevelID(5), .down)
            #expect(h.engine.snapshot.levels == levels)
            #expect(try h.auditRows().count == audit)
        }
    }

    @Test func aTurnedOffLevelIsSkippedAndCannotBeMoved() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            try h.engine.moveLevel(LevelID(1), .down)
            let order = h.engine.snapshot.levels.sorted { $0.sortOrder < $1.sortOrder }.compactMap(\.id)
            #expect(order.filter { $0 != LevelID(2) } == [3, 1, 4, 5].map(LevelID.init))
            #expect(throws: EngineError.levelDisabled(LevelID(2))) {
                try h.engine.moveLevel(LevelID(2), .up)
            }
        }
    }

    @Test func anUnknownLevelIsRefused() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.levelNotFound(LevelID(99))) {
                try h.engine.moveLevel(LevelID(99), .up)
            }
        }
    }

    @Test func theNextBuildFollowsTheNewOrder() async throws {
        try await withEngine { h in
            try separateEvent(h)
            try h.engine.moveLevel(LevelID(3), .up)
            try h.engine.moveLevel(LevelID(3), .up)
            try h.engine.buildSchedule(seed: 1)
            let groups = try h.storedHeats().map(\.group)
            #expect(Array(groups.prefix(4)) == Array(repeating: "level-3", count: 4))
        }
    }

    @Test func aBuiltScheduleReordersItsQueuedHeatsWithTheLevel() async throws {
        try await withEngine { h in
            try separateEvent(h)
            try h.engine.buildSchedule(seed: 1)
            let before = try h.storedHeats()
            try h.engine.moveLevel(LevelID(1), .down)
            let after = try h.storedHeats()
            #expect(after.map(\.sequence) == Array(1...12))
            #expect(
                after.map(\.group) == Array(repeating: "level-2", count: 4)
                    + Array(repeating: "level-1", count: 4) + Array(repeating: "level-3", count: 4))
            let level1 = before.filter { $0.group == "level-1" }.map(\.lanes)
            #expect(after.filter { $0.group == "level-1" }.map(\.lanes) == level1)
        }
    }

    @Test func heatsAlreadyRacedKeepTheirPlace() async throws {
        try await withEngine { h in
            try separateEvent(h)
            try h.engine.buildSchedule(seed: 1)
            let before = try h.storedHeats()
            try h.acceptHeat(before[0].id)
            try h.acceptHeat(before[1].id)
            try h.engine.moveLevel(LevelID(1), .down)
            let after = try h.storedHeats()
            #expect(after.prefix(2).map(\.id) == before.prefix(2).map(\.id))
            #expect(after.map(\.sequence) == Array(1...12))
            let queued = after.filter { $0.status == .queued }
            #expect(
                queued.map(\.group) == Array(repeating: "level-2", count: 4)
                    + Array(repeating: "level-1", count: 2) + Array(repeating: "level-3", count: 4))
        }
    }

    @Test func aMixedScheduleKeepsItsHeatsWhenALevelMoves() async throws {
        try await withEngine { h in
            try h.addReadyCars(4, level: 1)
            try h.addReadyCars(4, level: 2)
            try h.engine.buildSchedule(seed: 1)
            let before = try h.storedHeats()
            try h.engine.moveLevel(LevelID(1), .down)
            #expect(try h.storedHeats() == before)
        }
    }

    @Test func aMoveIsOneAuditedTransaction() async throws {
        try await withEngine { h in
            let before = try h.auditRows().count
            try h.engine.moveLevel(LevelID(2), .up)
            let rows = try h.auditRows().dropFirst(before)
            #expect(Set(rows.map(\.command)) == ["move-level"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.filter { $0.entity == "level" }.count == 2)
        }
    }
}

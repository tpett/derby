import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

let levelOne = LevelID(1)
let levelTwo = LevelID(2)

extension EngineHarness {
    /// Each car races every lane in its own done main heats at its own time.
    @discardableResult
    func seedLevel(_ level: Int64, times: [Int]) throws -> [EntryID] {
        try times.flatMap { try seedRaced(cars: 1, level: level, timeUs: $0) }
    }

    /// One fully raced car in each of the five default levels, level 1 fastest.
    @discardableResult
    func seedFiveLevels() throws -> [EntryID] {
        try (1...5).flatMap { try seedLevel(Int64($0), times: [3_000_000 + $0 * 100_000]) }
    }

    func championHeats() throws -> [StoredHeat] {
        let ids = try store.database.read {
            try Int64.fetchSet($0, sql: "SELECT id FROM heat WHERE stage = 'champion'")
        }
        return try storedHeats(laneCount: engine.snapshot.settings.laneCount)
            .filter { ids.contains($0.id) }
    }

    func heatCount(stage: HeatStage) throws -> Int {
        try store.database.read {
            try Int.fetchOne(
                $0, sql: "SELECT COUNT(*) FROM heat WHERE stage = ?", arguments: [stage.rawValue])!
        }
    }

    /// Accepts a champion-stage heat; a car absent from `times` finishes at 3.5 s.
    func acceptChampionHeat(_ id: Int64, times: [Int64: Int] = [:], at accepted: Int64 = 20) throws {
        try store.database.write { db in
            for lane in try HeatLaneRecord.filter(Column("heat_id") == id).fetchAll(db) {
                var run = RunRecord(
                    heatID: id, attempt: 1, lane: lane.lane, entryID: lane.entryID,
                    timeUs: times[lane.entryID] ?? 3_500_000, outcome: .finished, source: .manual,
                    acceptedAt: Timestamp(microsecondsSinceEpoch: accepted))
                try run.insert(db)
            }
            try db.execute(sql: "UPDATE heat SET status = 'done' WHERE id = ?", arguments: [id])
        }
        try engine.reload()
    }

    /// Races the whole champion race so each finalist runs each lane, finalist `n` at the same
    /// time in every lane.
    func raceChampion(_ times: [Int64: Int]) throws {
        for heat in try championHeats() { try acceptChampionHeat(heat.id, times: times) }
    }

    @discardableResult
    func builtChampion(seed: UInt64 = 1) throws -> ChampionBuild {
        guard case .built(let build) = try engine.buildChampionRace(seed: seed) else {
            throw ChampionTestError.expectedImmediateBuild
        }
        return build
    }

    func proposal(seed: UInt64 = 1) throws -> ChampionProposal {
        guard case .needsConfirmation(let proposal) = try engine.buildChampionRace(seed: seed)
        else { throw ChampionTestError.expectedProposal }
        return proposal
    }

    func runCount(heat: Int64) throws -> Int {
        try store.database.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM run WHERE heat_id = ?", arguments: [heat])!
        }
    }

    func mainHeat(of car: EntryID, lane: Int) throws -> Int {
        try store.database.read {
            try Int.fetchOne(
                $0,
                sql: """
                    SELECT run.heat_id FROM run JOIN heat ON heat.id = run.heat_id
                    WHERE run.entry_id = ? AND run.lane = ? AND heat.stage = 'main'
                    """, arguments: [car.rawValue, lane])!
        }
    }

    func championRuns() throws -> [String] {
        try store.database.read {
            try Row.fetchAll(
                $0,
                sql: """
                    SELECT run.* FROM run JOIN heat ON heat.id = run.heat_id
                    WHERE heat.stage = 'champion' ORDER BY run.id
                    """
            ).map(\.description)
        }
    }

    func tablesSnapshot() throws -> [String] {
        try store.database.read { db in
            try ["heat", "heat_lane", "run", "run_off_round", "schedule"].map { table in
                try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY 1, 2").map(\.description)
                    .joined(separator: "|")
            }
        }
    }
}

enum ChampionTestError: Error {
    case expectedImmediateBuild
    case expectedProposal
}

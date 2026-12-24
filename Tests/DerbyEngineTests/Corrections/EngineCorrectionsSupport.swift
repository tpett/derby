import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

struct LaneSeed {
    var outcome: LaneOutcome = .finished
    var timeUs: Int?

    static func finished(_ micros: Int) -> LaneSeed { LaneSeed(outcome: .finished, timeUs: micros) }
    static let jumped = LaneSeed(outcome: .jumpedRail, timeUs: nil)
    static let disabled = LaneSeed(outcome: .disabled, timeUs: nil)
}

extension EngineHarness {
    /// Runs are accepted at `acceptedAt`; nil seeds a pending result.
    @discardableResult
    func seedHeat(
        _ status: HeatStatus = .done, sequence: Int = 1, cars: [Int: Int64]? = nil,
        lanes: [Int] = [1, 2, 3, 4], group: String = "level-1", stage: HeatStage = .main,
        kind: HeatKind = .scheduled, counts: Bool = true, results: [Int: LaneSeed] = [:],
        acceptedAt: Int64? = 10, attempt: Int = 1, withRuns: Bool = true
    ) throws -> SeededHeat {
        var placed: [Int: Int64] = cars ?? [:]
        if cars == nil {
            for lane in lanes { placed[lane] = try addEntry(number: try rowCount("entry") + 1) }
        }
        let fixed = placed
        let id = try store.perform("seed-corrections-heat", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: stage, groupKey: group, sequence: sequence, kind: kind, counts: counts,
                status: status, scheduleID: nil)
            let id = try tx.insert(&heat)
            for (lane, entry) in fixed {
                try tx.insertLane(HeatLaneRecord(heatID: id, lane: lane, entryID: entry))
            }
            for lane in fixed.keys.sorted() where withRuns {
                let seed = results[lane] ?? .finished(3_000_000 + lane * 100_000)
                var run = RunRecord(
                    heatID: id, attempt: attempt, lane: lane, entryID: fixed[lane]!,
                    timeUs: seed.timeUs, outcome: seed.outcome, source: .manual,
                    acceptedAt: acceptedAt.map(at))
                try tx.insert(&run)
            }
            return id
        }
        try engine.reload()
        return SeededHeat(id: Int(id), entries: placed)
    }

    func allRuns() throws -> [RunRecord] {
        try store.database.read { try RunRecord.order(Column("id")).fetchAll($0) }
    }

    func heatRecord(_ id: Int) throws -> HeatRecord {
        try store.database.read { try HeatRecord.fetchOne($0, key: Int64(id))! }
    }

    func laneRow(_ id: Int, laneCount: Int = 4) throws -> [Int64?] {
        try storedHeats(laneCount: laneCount).first { $0.id == Int64(id) }!.lanes
    }

    func entryRecord(_ id: Int64) throws -> EntryRecord {
        try store.database.read { try EntryRecord.fetchOne($0, key: id)! }
    }

    func setLaneCount(_ count: Int) throws {
        try engine.updateSettings { $0.laneCount = count }
    }

    func countingRuns(stage: HeatStage = .main) throws -> [CountingKey: Run] {
        let heats = try store.database.read { try HeatRecord.fetchAll($0) }.map {
            Heat(
                id: Int($0.id!), stage: $0.stage, kind: $0.kind, sequence: $0.sequence,
                counts: $0.counts, status: $0.status)
        }
        return Scoring.countingRuns(runs: try allRuns().map(Run.init(record:)), heats: heats, stage: stage)
    }

    /// Accepts every present car's lane, as the engine's accept does.
    func acceptPresent(_ id: Int64, at accepted: Int64 = 10) throws {
        try store.database.write { db in
            let lanes = try HeatLaneRecord.filter(Column("heat_id") == id).fetchAll(db)
            for lane in lanes {
                let entry = try EntryRecord.fetchOne(db, key: lane.entryID)!
                guard entry.withdrawnAt == nil, entry.removedAt == nil else { continue }
                var run = RunRecord(
                    heatID: id, attempt: 1, lane: lane.lane, entryID: lane.entryID,
                    timeUs: 3_000_000 + lane.lane, outcome: .finished, source: .manual,
                    acceptedAt: Timestamp(microsecondsSinceEpoch: accepted))
                try run.insert(db)
            }
            try db.execute(sql: "UPDATE heat SET status = 'done' WHERE id = ?", arguments: [id])
        }
    }
}

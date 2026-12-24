import DerbyCore
import DerbyStore
import Foundation
import GRDB

@testable import DerbyEngine

struct StoredHeat: Equatable {
    var id: Int64
    var group: String
    var sequence: Int
    var kind: HeatKind
    var counts: Bool
    var status: HeatStatus
    var lanes: [Int64?]
}

extension EngineHarness {
    @discardableResult
    func addReadyCar(
        number: Int? = nil, level: Int64? = 1, class racerClass: RacerClass = .official
    ) throws -> EntryID {
        let id = try store.perform("seed-ready-car", at: at(1)) { tx in
            var entry = EntryRecord(
                racerName: "Racer \(number ?? 0)", carName: "Car \(number ?? 0)", carNumber: number,
                levelID: racerClass == .open ? nil : level.map(LevelID.init), class: racerClass,
                bodyType: .wood, checkedIn: true, weight: Weight(hundredths: 450),
                inspection: .passed)
            return try tx.insert(&entry)
        }
        try engine.reload()
        return EntryID(id)
    }

    @discardableResult
    func addReadyCars(_ count: Int, level: Int64? = 1, class racerClass: RacerClass = .official)
        throws -> [EntryID]
    {
        let first = try entryCount() + 1
        return try (0..<count).map {
            try addReadyCar(number: first + $0, level: level, class: racerClass)
        }
    }

    func storedHeats(laneCount: Int = 4) throws -> [StoredHeat] {
        try store.database.read { db in
            let lanes = try HeatLaneRecord.fetchAll(db)
            return try HeatRecord.order(Column("sequence"), Column("id")).fetchAll(db).map { heat in
                var row = [Int64?](repeating: nil, count: laneCount)
                for lane in lanes where lane.heatID == heat.id! { row[lane.lane - 1] = lane.entryID }
                return StoredHeat(
                    id: heat.id!, group: heat.groupKey, sequence: heat.sequence, kind: heat.kind,
                    counts: heat.counts, status: heat.status, lanes: row)
            }
        }
    }

    func storedSchedules() throws -> [ScheduleRecord] {
        try store.database.read { try ScheduleRecord.fetchAll($0) }
    }

    func rowCount(_ table: String) throws -> Int {
        try store.database.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")!
        }
    }

    func forceOpenClass(enabled: Bool) throws {
        try store.database.write {
            try $0.execute(sql: "UPDATE settings SET open_class_enabled = ?", arguments: [enabled])
        }
        try engine.reload()
    }

    func setHeatStatus(_ id: Int64, _ status: HeatStatus) throws {
        try store.database.write {
            try $0.execute(
                sql: "UPDATE heat SET status = ? WHERE id = ?", arguments: [status.rawValue, id])
        }
    }

    func acceptHeat(_ id: Int64, at accepted: Int64 = 10) throws {
        try store.database.write { db in
            let lanes = try HeatLaneRecord.filter(Column("heat_id") == id).fetchAll(db)
            for lane in lanes {
                var run = RunRecord(
                    heatID: id, attempt: 1, lane: lane.lane, entryID: lane.entryID,
                    timeUs: 3_000_000 + lane.lane, outcome: .finished, source: .manual,
                    acceptedAt: Timestamp(microsecondsSinceEpoch: accepted))
                try run.insert(db)
            }
            try db.execute(sql: "UPDATE heat SET status = 'done' WHERE id = ?", arguments: [id])
        }
    }

    func addPendingRun(_ heatID: Int64, entry: Int64) throws {
        try store.database.write { db in
            var run = RunRecord(
                heatID: heatID, attempt: 1, lane: 1, entryID: entry, timeUs: 3_000_000,
                outcome: .finished, source: .timer, acceptedAt: nil)
            try run.insert(db)
            try db.execute(sql: "UPDATE heat SET status = 'staged' WHERE id = ?", arguments: [heatID])
        }
    }

    func sets(heats: [StoredHeat]) -> [[Int64?]] { heats.map(\.lanes) }
}

func ids(_ cars: [EntryID]) -> [Int64] { cars.map(\.rawValue) }

func laneCoverage(_ heats: [StoredHeat], laneCount: Int) -> [Int64: [Int]] {
    var seen: [Int64: [Int]] = [:]
    for heat in heats {
        for (index, car) in heat.lanes.enumerated() {
            if let car { seen[car, default: []].append(index + 1) }
        }
    }
    return seen.mapValues { $0.sorted() }
}

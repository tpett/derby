import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

extension EngineHarness {
    /// Every car races each lane once in its own done main heat, all at `timeUs`, so the cars tie.
    @discardableResult
    func seedRaced(
        cars count: Int, level: Int64? = 1, class racerClass: RacerClass = .official,
        timeUs: Int = 3_000_000
    ) throws -> [EntryID] {
        let lanes = engine.snapshot.settings.laneCount
        let ids = try (0..<count).map { _ in
            try addEntry(number: try rowCount("entry") + 1, level: level, class: racerClass)
        }
        let key = racerClass == .open ? "open" : "level-\(level ?? 1)"
        try store.perform("seed-raced", at: at(1)) { tx in
            var sequence = try tx.heatRecords().map(\.sequence).max() ?? 0
            for id in ids {
                for lane in 1...lanes {
                    sequence += 1
                    var heat = HeatRecord(
                        stage: .main, groupKey: key, sequence: sequence, kind: .scheduled,
                        counts: true, status: .done, scheduleID: nil)
                    let heatID = try tx.insert(&heat)
                    try tx.insertLane(HeatLaneRecord(heatID: heatID, lane: lane, entryID: id))
                    var run = RunRecord(
                        heatID: heatID, attempt: 1, lane: lane, entryID: id, timeUs: timeUs,
                        outcome: .finished, source: .manual, acceptedAt: at(10))
                    try tx.insert(&run)
                }
            }
        }
        try engine.reload()
        return ids.map(EntryID.init)
    }

    func queueMainHeat(sequence: Int) throws {
        try store.perform("seed-queued", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: .main, groupKey: "level-1", sequence: sequence, kind: .scheduled,
                counts: true, status: .queued, scheduleID: nil)
            try tx.insert(&heat)
        }
        try engine.reload()
    }

    /// Accepts a run-off heat's lanes directly, at `acceptedAt` so rounds keep their order.
    func acceptRunOff(heat: Int, times: [(EntryID, Int?)], acceptedAt: Int64) throws {
        try store.database.write { db in
            let lanes = try HeatLaneRecord.filter(Column("heat_id") == Int64(heat)).fetchAll(db)
            for (car, time) in times {
                let lane = try #require(lanes.first { $0.entryID == car.rawValue })
                let attempt = try Int.fetchOne(
                    db, sql: "SELECT COALESCE(MAX(attempt), 0) + 1 FROM run WHERE heat_id = ? AND lane = ?",
                    arguments: [heat, lane.lane])!
                var run = RunRecord(
                    heatID: Int64(heat), attempt: attempt, lane: lane.lane, entryID: car.rawValue,
                    timeUs: time, outcome: time == nil ? .dnf : .finished, source: .manual,
                    acceptedAt: at(acceptedAt))
                try run.insert(db)
            }
            try db.execute(sql: "UPDATE heat SET status = 'done' WHERE id = ?", arguments: [heat])
        }
        try engine.reload()
    }

    func storedRounds() throws -> [StoredRunOffRound] { try store.loadRunOffRounds() }

    func runOffHeats() throws -> [StoredHeat] {
        let ids = try store.database.read {
            try Int64.fetchSet($0, sql: "SELECT id FROM heat WHERE stage = 'runoff'")
        }
        return try storedHeats(laneCount: engine.snapshot.settings.laneCount)
            .filter { ids.contains($0.id) }
    }

    func onlyTie() throws -> RunOffTie {
        let ties = engine.snapshot.runOffs.ties
        try #require(ties.count == 1)
        return ties[0]
    }
}

func runOffSlots(_ lanes: [Int: Int64]) -> [RunOffLaneSlot] {
    lanes.sorted { $0.key < $1.key }.map { RunOffLaneSlot(lane: $0.key, entry: EntryID($0.value)) }
}

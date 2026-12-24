import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation

@testable import DerbyApp

@MainActor
extension SettingsFixture {
    @discardableResult
    func raceMainCar(_ number: Int, level: Int64 = 1, timeUs: Int = 3_000_000) throws -> EntryID {
        let id = try addEntry(number: number, level: level)
        let lanes = engine.snapshot.settings.laneCount
        try store.perform("seed-raced", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            var sequence = try tx.heatRecords().map(\.sequence).max() ?? 0
            for lane in 1...lanes {
                sequence += 1
                var heat = HeatRecord(
                    stage: .main, groupKey: "level-\(level)", sequence: sequence,
                    kind: .scheduled, counts: true, status: .done, scheduleID: nil)
                let heatID = try tx.insert(&heat)
                try tx.insertLane(HeatLaneRecord(heatID: heatID, lane: lane, entryID: id))
                var run = RunRecord(
                    heatID: heatID, attempt: 1, lane: lane, entryID: id, timeUs: timeUs,
                    outcome: .finished, source: .manual,
                    acceptedAt: Timestamp(microsecondsSinceEpoch: 10))
                try tx.insert(&run)
            }
        }
        try engine.reload()
        return EntryID(id)
    }

    func raceChampionHeats() throws {
        try store.perform("seed-champion-runs", at: Timestamp(microsecondsSinceEpoch: 20)) { tx in
            let lanes = try tx.heatLaneRecords()
            for var heat in try tx.heatRecords() where heat.stage == .champion {
                for lane in lanes where lane.heatID == heat.id! {
                    var run = RunRecord(
                        heatID: heat.id!, attempt: 1, lane: lane.lane, entryID: lane.entryID,
                        timeUs: 3_500_000, outcome: .finished, source: .manual,
                        acceptedAt: Timestamp(microsecondsSinceEpoch: 20))
                    try tx.insert(&run)
                }
                heat.status = .done
                try tx.update(
                    heat, changes: [FieldChange(field: "status", old: "queued", new: "done")],
                    reason: nil)
            }
        }
        try engine.reload()
    }

    func runFirstChampionHeat() throws {
        try store.perform("seed-champion-running", at: Timestamp(microsecondsSinceEpoch: 20)) { tx in
            guard var heat = try tx.heatRecords().first(where: { $0.stage == .champion }) else {
                return
            }
            heat.status = .running
            try tx.update(
                heat, changes: [FieldChange(field: "status", old: "queued", new: "running")],
                reason: nil)
        }
        try engine.reload()
    }

    var championHeats: [ScheduledHeat] {
        engine.snapshot.schedule.heats.filter { $0.stage == .champion }
    }
}

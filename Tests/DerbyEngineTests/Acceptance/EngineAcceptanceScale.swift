import DerbyCore
import DerbyStore
import Foundation

@testable import DerbyEngine

struct ScaledEvent {
    var scheduledHeats: Int
    var totalHeats: Int
    var firstQueued: Int
    var doneScheduled: Int
    var entries: [EntryID]
}

extension EngineHarness {
    /// Seeds `official` cars across levels 1...4 and `open` Open cars straight into the store, builds
    /// the real schedule, then adds raced and queued extra heats until `totalHeats` exist.
    func seedScaledEvent(
        official: Int, open: Int, totalHeats: Int, racedScheduled: Int
    ) throws -> ScaledEvent {
        let ids = try store.perform("seed-scale-entries", at: at(1)) { tx -> [Int64] in
            var made: [Int64] = []
            for index in 0..<(official + open) {
                let isOpen = index >= official
                var entry = EntryRecord(
                    racerName: "Racer \(index + 1)", carName: "Car \(index + 1)",
                    carNumber: index + 1, levelID: isOpen ? nil : LevelID(Int64(index % 4 + 1)),
                    class: isOpen ? .open : .official, bodyType: .wood, checkedIn: true,
                    weight: Weight(hundredths: 450), inspection: .passed)
                made.append(try tx.insert(&entry))
            }
            return made
        }
        try engine.reload()
        let build = try engine.buildSchedule(seed: 20_270_101)

        try store.perform("seed-scale-raced", at: at(1)) { tx in
            let heats = try tx.heatRecords().sorted { $0.sequence < $1.sequence }
            let lanes = Dictionary(grouping: try tx.heatLaneRecords(), by: \.heatID)
            for heat in heats.prefix(racedScheduled) {
                for lane in lanes[heat.id!] ?? [] {
                    var run = RunRecord(
                        heatID: heat.id!, attempt: 1, lane: lane.lane, entryID: lane.entryID,
                        timeUs: 3_000_000 + lane.lane * 10_000 + Int(lane.entryID) * 7,
                        outcome: .finished, source: .manual, acceptedAt: at(10))
                    try tx.insert(&run)
                }
                var done = heat
                done.status = .done
                try tx.update(
                    done, changes: [FieldChange(field: "status", old: "queued", new: "done")],
                    reason: nil)
            }
            var sequence = heats.map(\.sequence).max() ?? 0
            let extra = max(0, totalHeats - heats.count)
            for index in 0..<extra {
                sequence += 1
                let raced = index % 3 != 2
                var heat = HeatRecord(
                    stage: .main, groupKey: "all", sequence: sequence, kind: .oneOff,
                    counts: false, status: raced ? .done : .queued, scheduleID: nil)
                let id = try tx.insert(&heat)
                for lane in 1...4 {
                    let car = ids[(index * 4 + lane) % ids.count]
                    try tx.insertLane(HeatLaneRecord(heatID: id, lane: lane, entryID: car))
                    guard raced else { continue }
                    var run = RunRecord(
                        heatID: id, attempt: 1, lane: lane, entryID: car, timeUs: 3_100_000,
                        outcome: .finished, source: .manual, acceptedAt: at(11))
                    try tx.insert(&run)
                }
            }
        }
        try engine.reload()
        let queued = engine.snapshot.schedule.heats.filter { $0.status == .queued && $0.counts }
        return ScaledEvent(
            scheduledHeats: build.totalHeats, totalHeats: engine.snapshot.schedule.heats.count,
            firstQueued: queued.min { $0.sequence < $1.sequence }!.id,
            doneScheduled: racedScheduled, entries: ids.map(EntryID.init))
    }
}

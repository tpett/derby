import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

struct SeededHeat {
    var id: Int
    var entries: [Int: Int64]
}

extension EngineHarness {
    @discardableResult
    func raceHeat(
        _ status: HeatStatus = .queued, sequence: Int = 1, lanes: [Int] = [1, 2, 3, 4],
        group: String = "level-1", stage: HeatStage = .main
    ) throws -> SeededHeat {
        var cars: [Int: Int64] = [:]
        for lane in lanes { cars[lane] = try addEntry(number: try rowCount("entry") + 1) }
        let placed = cars
        let id = try store.perform("seed-heat", at: at(1)) { tx in
            var heat = HeatRecord(
                stage: stage, groupKey: group, sequence: sequence, kind: .scheduled, counts: true,
                status: status, scheduleID: nil)
            let id = try tx.insert(&heat)
            for (lane, entry) in placed {
                try tx.insertLane(HeatLaneRecord(heatID: id, lane: lane, entryID: entry))
            }
            return id
        }
        try engine.reload()
        return SeededHeat(id: Int(id), entries: cars)
    }

    /// One unaccepted timer run per lane in `times`; a nil time is a lane the timer left blank.
    func seedPending(
        _ heat: SeededHeat, _ times: [Int: Int?], source: PendingResult.Source = .timer
    ) throws {
        try store.database.write { db in
            let attempt = try Int.fetchOne(
                db, sql: "SELECT COALESCE(MAX(attempt), 0) + 1 FROM run WHERE heat_id = ?",
                arguments: [heat.id])!
            for lane in times.keys.sorted() {
                var run = RunRecord(
                    heatID: Int64(heat.id), attempt: attempt, lane: lane, entryID: heat.entries[lane]!,
                    timeUs: times[lane]!, outcome: .finished, source: source, acceptedAt: nil)
                try run.insert(db)
            }
        }
    }

    func status(_ heat: SeededHeat) throws -> HeatStatus { try heatStatus(Int64(heat.id)) }

    func runs(_ heat: SeededHeat) throws -> [RunRecord] { try runs(heat: Int64(heat.id)) }

    func auditRows(command: String) throws -> [AuditEntryRecord] {
        try auditRows().filter { $0.command == command }
    }

    func snapshotStatus(_ heat: SeededHeat) -> HeatStatus? {
        engine.snapshot.schedule.heats.first { $0.id == heat.id }?.status
    }
}

let standardTimes: [Int: Int?] = [1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000]

func typed(_ times: [Int: String], outcomes: [Int: LaneOutcome] = [:]) -> [TypedLaneResult] {
    Set(times.keys).union(outcomes.keys).sorted().map {
        TypedLaneResult(lane: $0, time: times[$0] ?? "", outcome: outcomes[$0] ?? .finished)
    }
}

let fourTyped = typed([1: "3.10", 2: "3.2", 3: "3.3", 4: "3.4"])

struct AuditedRun: Equatable {
    var heat: Int64
    var entry: Int64
    var attempt: Int
    var lane: Int
    var outcome: LaneOutcome
    var timeUs: Int?
    var source: PendingResult.Source

    init(_ run: RunRecord) {
        heat = run.heatID
        entry = run.entryID
        attempt = run.attempt
        lane = run.lane
        outcome = run.outcome
        timeUs = run.timeUs
        source = run.source
    }

    init?(reason: String) {
        var fields: [String: String] = [:]
        for token in reason.split(separator: " ") {
            let pair = token.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[String(pair[0])] = String(pair[1]) }
        }
        guard let heat = fields["heat"].flatMap(Int64.init),
            let entry = fields["entry"].flatMap(Int64.init),
            let attempt = fields["attempt"].flatMap(Int.init),
            let lane = fields["lane"].flatMap(Int.init),
            let outcome = fields["outcome"].flatMap(LaneOutcome.init(rawValue:)),
            let source = fields["source"].flatMap(PendingResult.Source.init(rawValue:)),
            let time = fields["time_us"]
        else { return nil }
        self.heat = heat
        self.entry = entry
        self.attempt = attempt
        self.lane = lane
        self.outcome = outcome
        self.timeUs = Int(time)
        self.source = source
    }
}

extension EngineHarness {
    func storedUnaccepted(_ heat: SeededHeat) throws -> [AuditedRun] {
        try runs(heat).filter { $0.acceptedAt == nil }.map(AuditedRun.init)
    }

    /// Every run deleted by `command`, rebuilt from its audit rows alone.
    func reconstructedDeletions(command: String) throws -> [AuditedRun] {
        try auditRows(command: command).filter { $0.entity == "run" && $0.reason != nil }.map {
            try #require(AuditedRun(reason: $0.reason ?? ""))
        }
    }
}

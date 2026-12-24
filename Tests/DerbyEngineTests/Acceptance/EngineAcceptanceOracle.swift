import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

/// Every table the standings come from, read straight from the database.
struct RawEvent {
    var title: String
    var levels: [Level]
    var entries: [Entry]
    var heats: [Heat]
    var runs: [Run]
    var runRecords: [RunRecord]
    var rounds: [RunOffRound]
    var settings: Settings
}

private enum OracleState: Equatable {
    case provisional
    case incomplete
    case complete(Int)
}

extension AcceptanceEvent {
    func loadRaw() throws -> RawEvent {
        let rounds = try store.loadRunOffRounds().map(\.round)
        return try store.database.read { db in
            let runs = try RunRecord.order(Column("id")).fetchAll(db)
            return RawEvent(
                title: try EventRecord.fetchOne(db)!.title,
                levels: try LevelRecord.fetchAll(db).map(Level.init(record:)),
                entries: try EntryRecord.fetchAll(db).map(Entry.init(record:)),
                heats: try HeatRecord.fetchAll(db).map(Heat.init(record:)),
                runs: runs.map(Run.init(record:)), runRecords: runs, rounds: rounds,
                settings: try SettingsRecord.fetchOne(db)!.settings)
        }
    }

    /// The facts that must hold after every step, not only at the end.
    func verify(_ label: String) throws {
        let raw = try loadRaw()
        #expect(
            try EngineSnapshot.load(from: store) == engine.snapshot,
            "\(label): snapshot is stale against the database")
        try verifyAuditTrail(label, raw)
        verifyStandings(label, raw)
    }

    // MARK: Audit trail

    private func verifyAuditTrail(_ label: String, _ raw: RawEvent) throws {
        let audit = try store.database.read {
            try AuditEntryRecord.order(Column("id")).fetchAll($0)
        }
        let groups = Dictionary(grouping: audit, by: \.groupID)
        for (group, rows) in groups {
            #expect(
                Set(rows.map(\.command)).count == 1,
                "\(label): group \(group) mixes commands \(Set(rows.map(\.command)))")
        }
        let runRows = audit.filter { $0.entity == "run" }
        let byRun = Dictionary(grouping: runRows, by: \.entityID)
        for run in raw.runRecords {
            let rows = byRun[run.id] ?? []
            #expect(
                rows.contains { $0.field == nil && $0.reason == nil },
                "\(label): run \(run.id!) has no insert audit row")
            if run.acceptedAt != nil {
                #expect(
                    rows.contains {
                        $0.command == "accept-heat" && ($0.field == nil || $0.field == "accepted_at")
                    }, "\(label): accepted run \(run.id!) has no acceptance audit row")
            }
        }
        let live = Set(raw.runRecords.compactMap(\.id))
        for (id, rows) in byRun {
            guard let id, !live.contains(id) else { continue }
            let deletion = rows.first { $0.reason != nil }
            #expect(deletion != nil, "\(label): run \(id) vanished without an audit row")
            #expect(
                !rows.contains { $0.field == "accepted_at" },
                "\(label): accepted run \(id) was deleted")
            #expect(
                !rows.contains { $0.reason == nil && $0.field == nil && $0.command == "accept-heat" },
                "\(label): run \(id) was inserted accepted and then deleted")
            #expect(
                deletion.map { AuditedRun(reason: $0.reason ?? "") != nil } ?? false,
                "\(label): deleted run \(id) lost its identity")
        }
    }

    // MARK: Standings

    private func verifyStandings(_ label: String, _ raw: RawEvent) {
        let groups: [RankingGroup] =
            raw.levels.compactMap { $0.id.map(RankingGroup.level) } + [.open]
        for group in groups {
            let standings = Ranking.standings(
                group: group, entries: raw.entries, runs: raw.runs, heats: raw.heats,
                runOffs: raw.rounds, settings: raw.settings)
            verifyRows(label, group, standings, raw)
        }
        let report = RunOffReport.make(
            levels: raw.levels, entries: raw.entries, runs: raw.runs, heats: raw.heats,
            rounds: raw.rounds, settings: raw.settings)
        #expect(report.ties == engine.snapshot.runOffs.ties, "\(label): run-off ties differ")
    }

    private func verifyRows(
        _ label: String, _ group: RankingGroup, _ standings: Standings, _ raw: RawEvent
    ) {
        var previous: (average: Int, place: Int, split: Bool)?
        var seenIncomplete = false
        for row in standings.rows {
            let expected = oracle(row.entry, raw)
            switch (row.score.state, expected) {
            case (.complete(let average), .complete(let value)):
                #expect(
                    average.hundredMicros == value,
                    "\(label): \(group) car \(row.entry.rawValue) average \(average.hundredMicros) != \(value)"
                )
                #expect(!seenIncomplete, "\(label): a finished car ranks below an unfinished one")
                if let previous {
                    #expect(previous.average <= value, "\(label): \(group) is out of order")
                    if previous.average < value {
                        #expect(row.place > previous.place, "\(label): \(group) places do not advance")
                    } else if !row.settledByRunOff, !previous.split {
                        #expect(row.place == previous.place, "\(label): \(group) tie got two places")
                    }
                }
                previous = (value, row.place, row.settledByRunOff)
            case (.incomplete, .incomplete):
                seenIncomplete = true
            case (.provisional, .provisional):
                seenIncomplete = true
            default:
                Issue.record(
                    "\(label): \(group) car \(row.entry.rawValue) is \(row.score.state), oracle \(expected)"
                )
            }
        }
    }

    /// The counting rules written out again, from raw runs, without `Scoring`.
    private func oracle(_ entry: EntryID, _ raw: RawEvent) -> OracleState {
        let counting = Set(
            raw.heats.filter { $0.counts && $0.status != .voided && $0.stage == .main }.map(\.id))
        var times: [Int?] = []
        for lane in 1...raw.settings.laneCount {
            let latest = raw.runs.filter {
                $0.entryID == entry && $0.lane == lane && $0.acceptedAt != nil
                    && counting.contains($0.heatID)
            }.max { ($0.acceptedAt!, $0.attempt, $0.heatID) < ($1.acceptedAt!, $1.attempt, $1.heatID) }
            guard let latest else { return .provisional }
            times.append(latest.outcome == .finished ? latest.timeUs : nil)
        }
        var finished = times.compactMap { $0 }
        var unfinished = times.count - finished.count
        if raw.settings.dropSlowest {
            if unfinished > 0 {
                unfinished -= 1
            } else if let slowest = finished.max(), let index = finished.firstIndex(of: slowest) {
                finished.remove(at: index)
            }
        }
        guard unfinished == 0, !finished.isEmpty else { return .incomplete }
        let divisor = finished.count * 100
        return .complete((2 * finished.reduce(0, +) + divisor) / (2 * divisor))
    }

    // MARK: Whole event

    func verifyFinished(_ label: String) throws {
        let raw = try loadRaw()
        let heats = engine.snapshot.schedule.heats
        #expect(!heats.isEmpty)
        for heat in heats {
            #expect(
                heat.status == .done || heat.status == .voided,
                "\(label): heat \(heat.id) is still \(heat.status)")
        }
        let active = raw.entries.filter { !$0.isWithdrawn && !$0.isRemoved }
        let scheduled = Set(heats.flatMap { $0.lanes.compactMap { $0 } })
        for car in active where scheduled.contains(car.id) {
            #expect(
                oracleComplete(car.id, raw),
                "\(label): car \(car.id.rawValue) never finished its lanes")
        }
        #expect(engine.snapshot.runOffs.ties.isEmpty, "\(label): a tie is still open")
        #expect(
            engine.snapshot.runOffs.rounds.allSatisfy {
                $0.status == .settled || $0.status == .tiedAgain || $0.status == .abandoned
                    || $0.status == .stale
            }, "\(label): a run-off is still waiting")
    }

    private func oracleComplete(_ entry: EntryID, _ raw: RawEvent) -> Bool {
        if case .complete = oracle(entry, raw) { return true }
        return false
    }

    /// The exported file is exactly the standings recomputed from the raw rows.
    func verifyExport(_ label: String) throws {
        let raw = try loadRaw()
        let url = root.appendingPathComponent("results.csv")
        try store.exportResultsCSV(to: url)
        let expected =
            Data([0xEF, 0xBB, 0xBF])
            + Data(
                ResultsCSV.document(
                    rows: ResultsCSV.rows(
                        title: raw.title, levels: raw.levels, entries: raw.entries, runs: raw.runs,
                        heats: raw.heats, runOffs: raw.rounds, settings: raw.settings)
                ).utf8)
        #expect(try Data(contentsOf: url) == expected, "\(label): export differs from the standings")
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let rows = text.split(separator: "\r\n", omittingEmptySubsequences: true)
        #expect(rows.count > 1, "\(label): the export has no cars")
    }
}

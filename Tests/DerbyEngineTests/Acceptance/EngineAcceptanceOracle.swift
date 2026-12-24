import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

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

    func verify(_ label: String) throws {
        let raw = try loadRaw()
        #expect(
            try EngineSnapshot.load(from: store) == engine.snapshot,
            "\(label): snapshot is stale against the database")
        try verifyAuditTrail(label, raw)
        verifyStandings(label, raw)
    }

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

    private func verifyStandings(_ label: String, _ raw: RawEvent) {
        let oracle = StandingsOracle(raw)
        let groups: [RankingGroup] =
            raw.levels.compactMap { $0.id.map(RankingGroup.level) } + [.open, .allLevels]
        for group in groups {
            let standings = Ranking.standings(
                group: group, entries: raw.entries, runs: raw.runs, heats: raw.heats,
                runOffs: raw.rounds, settings: raw.settings)
            let expected = oracle.standings(group)
            #expect(
                standings.rows.map { OracleRow($0) } == expected.rows,
                "\(label): \(group) rows differ from the raw-run oracle")
            let ties = Set(standings.awardTies.map { OracleTie(place: $0.place, entries: $0.entries.sorted()) })
            #expect(ties == Set(expected.awardTies), "\(label): \(group) award ties differ")
        }
        let report = RunOffReport.make(
            levels: raw.levels, entries: raw.entries, runs: raw.runs, heats: raw.heats,
            rounds: raw.rounds, settings: raw.settings)
        #expect(report.ties == engine.snapshot.runOffs.ties, "\(label): run-off ties differ")
    }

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
        if case .complete = StandingsOracle(raw).state(entry) { return true }
        return false
    }

    func verifyExport(_ label: String) throws {
        let raw = try loadRaw()
        let url = root.appendingPathComponent("results.csv")
        try store.exportResultsCSV(to: url)
        let expected = Data([0xEF, 0xBB, 0xBF]) + Data(StandingsOracle(raw).csv().utf8)
        let actual = try Data(contentsOf: url)
        #expect(
            actual == expected,
            "\(label): export differs from the oracle\n\(String(decoding: actual, as: UTF8.self))")
    }
}

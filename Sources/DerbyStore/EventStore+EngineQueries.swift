import DerbyCore
import GRDB

public struct EngineState: Sendable {
    public var event: EventRecord
    public var settings: SettingsRecord
    public var display: DisplayStateRecord
    public var levels: [LevelRecord]
    public var entries: [EntryRecord]
    public var photos: [PhotoRecord]
    public var hasAcceptedRun: Bool
    /// Active cars per level id; withdrawn cars count, removed ones do not. Absent means none.
    public var levelEntryCounts: [Int64: Int]
    public var openEntryCount: Int
    public var judging: JudgingState
}

extension EventStore {
    public func loadEngineState() throws -> EngineState {
        try database.read { db in
            guard let event = try EventRecord.fetchOne(db),
                let settings = try SettingsRecord.fetchOne(db),
                let display = try DisplayStateRecord.fetchOne(db)
            else { throw EventStoreError.notAnEvent(folder) }
            return EngineState(
                event: event, settings: settings, display: display,
                levels: try LevelRecord.order(Column("sort_order"), Column("id")).fetchAll(db),
                entries: try EntryRecord.order(Column("id")).fetchAll(db),
                photos: try PhotoRecord.order(Column("id")).fetchAll(db),
                hasAcceptedRun: try RunRecord.filter(Column("accepted_at") != nil).fetchCount(db)
                    > 0,
                levelEntryCounts: Dictionary(
                    uniqueKeysWithValues: try Row.fetchAll(
                        db,
                        sql: """
                            SELECT level_id, COUNT(*) AS cars FROM entry
                            WHERE removed_at IS NULL AND level_id IS NOT NULL GROUP BY level_id
                            """
                    ).map { (($0["level_id"] as Int64), ($0["cars"] as Int)) }),
                openEntryCount: try EntryRecord.filter(
                    Column("class") == RacerClass.open.rawValue && Column("removed_at") == nil
                ).fetchCount(db),
                judging: try loadJudgingState(db))
        }
    }
}

extension AuditTransaction {
    public func eventRecord() throws -> EventRecord {
        guard let event = try fetchOne(EventRecord.all()) else { throw AuditError.missingRowID }
        return event
    }

    public func settingsRecord() throws -> SettingsRecord {
        guard let settings = try fetchOne(SettingsRecord.all()) else {
            throw AuditError.missingRowID
        }
        return settings
    }

    public func displayStateRecord() throws -> DisplayStateRecord {
        guard let display = try fetchOne(DisplayStateRecord.all()) else {
            throw AuditError.missingRowID
        }
        return display
    }

    public func levelRecord(id: LevelID) throws -> LevelRecord? {
        try fetchOne(LevelRecord.filter(Column("id") == id.rawValue))
    }

    /// Withdrawn cars count; removed cars do not.
    public func activeEntryCount(level: LevelID) throws -> Int {
        try fetchCount(
            EntryRecord.filter(Column("level_id") == level.rawValue && Column("removed_at") == nil))
    }

    public func activeOpenEntryCount() throws -> Int {
        try fetchCount(
            EntryRecord.filter(
                Column("class") == RacerClass.open.rawValue && Column("removed_at") == nil))
    }

    public func hasAcceptedRun() throws -> Bool {
        try fetchCount(RunRecord.filter(Column("accepted_at") != nil)) > 0
    }
}

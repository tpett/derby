import DerbyCore
import DerbyStore
import GRDB

/// The scoring fields an edit would change once racing has started.
public struct ScoringChange: Sendable, Equatable {
    public var fields: [SettingsField]
}

public enum SettingsUpdate: Sendable, Equatable {
    case applied
    /// Nothing was written. Repeat the call with `confirmingScoringChange: true` to apply it.
    case needsConfirmation(ScoringChange)
}

extension RaceEngine {
    /// Applies `edit` to the stored settings, so fields it does not touch keep their stored value.
    @discardableResult
    public func updateSettings(
        confirmingScoringChange: Bool = false,
        _ edit: @Sendable (inout Settings) -> Void
    ) throws -> SettingsUpdate {
        try execute("update-settings") { tx in
            guard let record = try tx.fetchOne(SettingsRecord.all()) else {
                throw EventStoreError.notAnEvent(self.store.folder)
            }
            var next = record.settings
            edit(&next)
            if let field = next.firstInvalidField() { throw EngineError.invalidSetting(field) }
            let changed = next.changedFields(from: record.settings)
            guard !changed.isEmpty else { return .applied }

            let racingStarted =
                try tx.fetchCount(RunRecord.filter(Column("accepted_at") != nil)) > 0
            if racingStarted, let locked = changed.first(where: SettingsField.lockedAfterRacing.contains) {
                throw EngineError.settingLockedAfterRacing(locked)
            }
            if changed.contains(.openClassEnabled), !next.openClassEnabled {
                let cars = try tx.fetchCount(
                    EntryRecord.filter(
                        Column("class") == RacerClass.open.rawValue && Column("removed_at") == nil))
                if cars > 0 { throw EngineError.openClassHasCars(count: cars) }
            }
            let scoring = changed.filter(SettingsField.scoring.contains)
            if racingStarted, !scoring.isEmpty, !confirmingScoringChange {
                return .needsConfirmation(ScoringChange(fields: scoring))
            }

            var updated = record
            updated.settings = next
            try tx.update(
                updated,
                changes: changed.map {
                    FieldChange(field: $0.rawValue, old: record.settings.text(of: $0), new: next.text(of: $0))
                },
                reason: nil)
            return .applied
        }
    }

    public func setLevelEnabled(_ id: LevelID, enabled: Bool) throws {
        try execute("set-level-enabled") { tx in
            guard
                let level = try tx.fetchOne(LevelRecord.filter(Column("id") == id.rawValue))
            else { throw EngineError.levelNotFound(id) }
            guard level.enabled != enabled else { return }
            if !enabled {
                let cars = try tx.fetchCount(
                    EntryRecord.filter(
                        Column("level_id") == id.rawValue && Column("removed_at") == nil))
                if cars > 0 { throw EngineError.levelHasCars(id, count: cars) }
            }
            var updated = level
            updated.enabled = enabled
            try tx.update(
                updated,
                changes: [
                    FieldChange(
                        field: "enabled", old: level.enabled ? "1" : "0", new: enabled ? "1" : "0")
                ],
                reason: nil)
        }
    }
}

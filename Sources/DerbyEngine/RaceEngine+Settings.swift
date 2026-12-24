import DerbyCore
import DerbyStore

public struct SettingsChange: Sendable, Equatable {
    public var field: SettingsField
    public var old: String?
    public var new: String?
}

/// A scoring change that needs approval. It is bound to the stored settings it was computed from:
/// `confirm` applies exactly `after`, and only while the stored settings still equal `before`.
public struct ScoringProposal: Sendable, Equatable {
    public let before: Settings
    public let after: Settings

    public var changes: [SettingsChange] {
        after.changedFields(from: before).map {
            SettingsChange(field: $0, old: before.text(of: $0), new: after.text(of: $0))
        }
    }

    public var scoringFields: [SettingsField] {
        changes.map(\.field).filter(SettingsField.scoring.contains)
    }
}

public enum SettingsUpdate: Sendable, Equatable {
    case applied
    /// Nothing was written. Pass the proposal to `confirm` once the operator approves it.
    case needsConfirmation(ScoringProposal)
}

extension RaceEngine {
    /// Applies `edit` to the stored settings, so fields it does not touch keep their stored value.
    @discardableResult
    public func updateSettings(
        _ edit: @Sendable (inout Settings) -> Void
    ) throws -> SettingsUpdate {
        try execute("update-settings") { tx in
            let record = try tx.settingsRecord()
            var next = record.settings
            edit(&next)
            if let field = next.firstInvalidField(changingFrom: record.settings) {
                throw EngineError.invalidSetting(field)
            }
            return try Self.apply(next, over: record, confirmed: false, in: tx)
        }
    }

    public func confirm(_ proposal: ScoringProposal) throws {
        try execute("update-settings") { tx in
            let record = try tx.settingsRecord()
            guard record.settings == proposal.before else { throw EngineError.staleProposal }
            try Self.apply(proposal.after, over: record, confirmed: true, in: tx)
        }
    }

    public func setLevelEnabled(_ id: LevelID, enabled: Bool) throws {
        try execute("set-level-enabled") { tx in
            guard let level = try tx.levelRecord(id: id) else { throw EngineError.levelNotFound(id) }
            guard level.enabled != enabled else { return }
            if !enabled {
                let cars = try tx.activeEntryCount(level: id)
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

    @discardableResult
    private nonisolated static func apply(
        _ next: Settings, over record: SettingsRecord, confirmed: Bool, in tx: AuditTransaction
    ) throws -> SettingsUpdate {
        let changed = next.changedFields(from: record.settings)
        guard !changed.isEmpty else { return .applied }

        let racingStarted = try tx.hasAcceptedRun()
        if racingStarted, let locked = changed.first(where: SettingsField.lockedAfterRacing.contains) {
            throw EngineError.settingLockedAfterRacing(locked)
        }
        if changed.contains(.openClassEnabled), !next.openClassEnabled {
            let cars = try tx.activeOpenEntryCount()
            if cars > 0 { throw EngineError.openClassHasCars(count: cars) }
        }
        let proposal = ScoringProposal(before: record.settings, after: next)
        if racingStarted, !confirmed, !proposal.scoringFields.isEmpty {
            return .needsConfirmation(proposal)
        }

        var updated = record
        updated.settings = next
        try tx.update(
            updated,
            changes: proposal.changes.map {
                FieldChange(field: $0.field.rawValue, old: $0.old, new: $0.new)
            },
            reason: nil)
        return .applied
    }
}

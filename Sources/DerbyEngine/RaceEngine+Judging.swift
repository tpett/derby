import DerbyCore
import DerbyStore

public struct JudgeSummary: Sendable, Equatable {
    public var id: JudgeID
    public var name: String

    public init(id: JudgeID, name: String) {
        self.id = id
        self.name = name
    }
}

public struct JudgingSnapshot: Sendable, Equatable {
    public var judges: [JudgeSummary]
    public var votes: [Vote]
    public var rulings: [AwardRuling]
    /// Resolved against the current roster and settings, so flagged votes and rulings show here.
    public var report: DesignAwardReport

    static func make(
        _ state: JudgingState, levels: [LevelRecord], entries: [EntryRecord], settings: Settings
    ) -> JudgingSnapshot {
        let judges = state.judges.map { JudgeSummary(id: JudgeID($0.id!), name: $0.name) }
        let votes = state.votes.compactMap(\.vote)
        let rulings = state.rulings.compactMap(\.ruling)
        return JudgingSnapshot(
            judges: judges, votes: votes, rulings: rulings,
            report: DesignAwards.resolve(
                levels: levels.map(Level.init(record:)), entries: entries.map(Entry.init(record:)),
                settings: settings, judges: judges.map(\.id), votes: votes, rulings: rulings))
    }
}

/// A judge removal that needs approval because the judge has voted. It is bound to the votes it
/// was computed from: `confirm` deletes exactly these, and only while they are still the judge's votes.
public struct JudgeRemovalProposal: Sendable, Equatable {
    public let judge: JudgeSummary
    public let votes: [Vote]

    public var voteCount: Int { votes.count }
}

public enum JudgeRemoval: Sendable, Equatable {
    case removed
    /// Nothing was written. Pass the proposal to `confirm` once the operator approves it.
    case needsConfirmation(JudgeRemovalProposal)
}

extension Level {
    init(record: LevelRecord) {
        self.init(
            id: record.id.map(LevelID.init), name: record.name, sortOrder: record.sortOrder,
            enabled: record.enabled)
    }
}

extension RaceEngine {
    @discardableResult
    public func addJudge(_ name: String) throws -> JudgeID {
        let name = name.trimmedForJudging
        guard !name.isEmpty else { throw EngineError.judgeNameRequired }
        return try execute("add-judge") { tx in
            let next = (try tx.judgeRecords().map(\.sortOrder).max()).map { $0 + 1 } ?? 0
            var record = JudgeRecord(name: name, sortOrder: next)
            return JudgeID(try tx.insert(&record))
        }
    }

    /// A judge with votes is not removed until the operator approves the returned proposal.
    @discardableResult
    public func removeJudge(_ id: JudgeID) throws -> JudgeRemoval {
        try execute("remove-judge") { tx in
            let judge = try Self.judge(id, in: tx)
            let votes = try tx.voteRecords(judge: id)
            if !votes.isEmpty {
                return .needsConfirmation(
                    JudgeRemovalProposal(
                        judge: JudgeSummary(id: id, name: judge.name),
                        votes: votes.compactMap(\.vote)))
            }
            try tx.delete(judge, reason: nil)
            return .removed
        }
    }

    public func confirm(_ proposal: JudgeRemovalProposal) throws {
        try execute("remove-judge") { tx in
            guard let judge = try tx.judgeRecord(id: proposal.judge.id) else {
                throw EngineError.staleProposal
            }
            let votes = try tx.voteRecords(judge: proposal.judge.id)
            guard Set(votes.compactMap(\.vote)) == Set(proposal.votes),
                votes.count == proposal.votes.count
            else { throw EngineError.staleProposal }
            for vote in votes { try tx.delete(vote, reason: nil) }
            try tx.delete(judge, reason: nil)
        }
    }

    /// One vote per judge per award; a second vote replaces the first.
    public func castVote(judge: JudgeID, key: AwardKey, entry: EntryID) throws {
        try execute("cast-vote") { tx in
            _ = try Self.judge(judge, in: tx)
            try Self.requireEligible(entry, for: key, in: tx)
            if let existing = try tx.voteRecord(judge: judge, key: key) {
                guard existing.entryID != entry.rawValue else { return }
                var updated = existing
                updated.entryID = entry.rawValue
                try tx.update(
                    updated,
                    changes: [
                        FieldChange(
                            field: "entry_id", old: String(existing.entryID),
                            new: String(entry.rawValue))
                    ], reason: nil)
            } else {
                var record = VoteRecord(judge: judge, key: key, entry: entry)
                try tx.insert(&record)
            }
        }
    }

    /// Also clears a flagged vote, whose award or car may no longer be in the report.
    public func clearVote(judge: JudgeID, key: AwardKey) throws {
        try execute("clear-vote") { tx in
            _ = try Self.judge(judge, in: tx)
            guard let existing = try tx.voteRecord(judge: judge, key: key) else { return }
            try tx.delete(existing, reason: nil)
        }
    }

    public func recordWinner(key: AwardKey, entry: EntryID) throws {
        try execute("record-winner") { tx in try Self.rule(key, entry, in: tx) }
    }

    /// The Race Judge's decision. It may settle any award, not only a tie.
    public func setRuling(key: AwardKey, entry: EntryID) throws {
        try execute("set-ruling") { tx in try Self.rule(key, entry, in: tx) }
    }

    /// Also clears a ruling that is flagged because its car left the group.
    public func clearRuling(key: AwardKey) throws {
        try execute("clear-ruling") { tx in
            guard let existing = try tx.rulingRecord(key: key) else { return }
            try tx.delete(existing, reason: nil)
        }
    }

    private nonisolated static func rule(
        _ key: AwardKey, _ entry: EntryID, in tx: AuditTransaction
    ) throws {
        try requireEligible(entry, for: key, in: tx)
        try requireUndecidedByVotes(key, in: tx)
        if let existing = try tx.rulingRecord(key: key) {
            guard existing.entryID != entry.rawValue else { return }
            var updated = existing
            updated.entryID = entry.rawValue
            try tx.update(
                updated,
                changes: [
                    FieldChange(
                        field: "entry_id", old: String(existing.entryID), new: String(entry.rawValue))
                ], reason: nil)
        } else {
            var record = AwardRulingRecord(key: key, entry: entry)
            try tx.insert(&record)
        }
    }

    private nonisolated static func judge(_ id: JudgeID, in tx: AuditTransaction) throws
        -> JudgeRecord
    {
        guard let record = try tx.judgeRecord(id: id) else { throw EngineError.judgeNotFound(id) }
        return record
    }

    private nonisolated static func requireUndecidedByVotes(
        _ key: AwardKey, in tx: AuditTransaction
    ) throws {
        let report = DesignAwards.resolve(
            levels: try tx.levelRecords().map(Level.init(record:)),
            entries: try tx.entryRecords().map(Entry.init(record:)),
            settings: try tx.settingsRecord().settings,
            judges: try tx.judgeRecords().map { JudgeID($0.id!) },
            votes: try tx.voteRecords().compactMap(\.vote), rulings: [])
        if case .decided(let winner, _)? = report.awards.first(where: { $0.key == key })?.status {
            throw EngineError.awardAlreadyDecided(key, winner: winner)
        }
    }

    private nonisolated static func requireEligible(
        _ entry: EntryID, for key: AwardKey, in tx: AuditTransaction
    ) throws {
        let report = DesignAwards.resolve(
            levels: try tx.levelRecords().map(Level.init(record:)),
            entries: try tx.entryRecords().map(Entry.init(record:)),
            settings: try tx.settingsRecord().settings, judges: [], votes: [], rulings: [])
        guard let award = report.awards.first(where: { $0.key == key }) else {
            throw EngineError.awardNotFound(key)
        }
        guard award.eligible.contains(entry) else {
            throw EngineError.entryNotEligibleForAward(entry, key)
        }
    }
}

extension String {
    fileprivate var trimmedForJudging: String {
        var scalars = Substring(self)
        while let first = scalars.first, first.isWhitespace { scalars.removeFirst() }
        while let last = scalars.last, last.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }
}

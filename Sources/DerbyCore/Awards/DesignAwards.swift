public struct JudgeID: Hashable, Comparable, Sendable {
    public var rawValue: Int64
    public init(_ rawValue: Int64) { self.rawValue = rawValue }
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum DesignAward: String, Hashable, Sendable, CaseIterable {
    case mostCreative
    case mostPatriotic
    case mostRealistic
    case mostTrailLifeLike

    public var title: String {
        switch self {
        case .mostCreative: "Most Creative"
        case .mostPatriotic: "Most Patriotic"
        case .mostRealistic: "Most Realistic"
        case .mostTrailLifeLike: "Most Trail Life-Like"
        }
    }
}

/// `.all` is the stored `all` sentinel for a dimension merged in Settings.
public enum AwardScope<Value: Hashable & Sendable>: Hashable, Sendable {
    case only(Value)
    case all
}

public struct AwardKey: Hashable, Sendable {
    public var award: DesignAward
    public var level: AwardScope<LevelID>
    public var bodyType: AwardScope<BodyType>

    public init(
        award: DesignAward, level: AwardScope<LevelID>, bodyType: AwardScope<BodyType>
    ) {
        self.award = award
        self.level = level
        self.bodyType = bodyType
    }

    func admits(_ entry: Entry) -> Bool {
        guard entry.class == .official, let entryLevel = entry.levelID else { return false }
        if case .only(let id) = level, id != entryLevel { return false }
        if case .only(let body) = bodyType, body != entry.bodyType { return false }
        return true
    }
}

public struct Vote: Hashable, Sendable {
    public var judge: JudgeID
    public var key: AwardKey
    public var entry: EntryID

    public init(judge: JudgeID, key: AwardKey, entry: EntryID) {
        self.judge = judge
        self.key = key
        self.entry = entry
    }
}

public struct AwardRuling: Hashable, Sendable {
    public var key: AwardKey
    public var entry: EntryID

    public init(key: AwardKey, entry: EntryID) {
        self.key = key
        self.entry = entry
    }
}

public enum IgnoredVoteReason: Hashable, Sendable {
    case carNotEligible
    case unknownJudge
    case noSuchAward
}

public struct IgnoredVote: Hashable, Sendable {
    public var vote: Vote
    public var reason: IgnoredVoteReason

    public init(vote: Vote, reason: IgnoredVoteReason) {
        self.vote = vote
        self.reason = reason
    }
}

public enum DesignAwardBasis: Hashable, Sendable {
    case votes
    case ruling
}

public enum DesignAwardStatus: Hashable, Sendable {
    case awaitingVotes(missingJudges: Int)
    /// Entries sharing the top vote count, ascending.
    case tied([EntryID])
    case decided(winner: EntryID, basis: DesignAwardBasis)
}

public struct DesignAwardResult: Hashable, Sendable {
    public var key: AwardKey
    public var groupLabel: String
    public var eligible: [EntryID]
    public var tally: [EntryID: Int]
    public var status: DesignAwardStatus
    public var ignoredVotes: [IgnoredVote]
    public var ignoredRuling: AwardRuling?

    public var title: String { key.award.title }
}

public struct DesignAwardReport: Hashable, Sendable {
    public static let minimumJudges = 3

    public var awards: [DesignAwardResult]
    public var hasTooFewJudges: Bool
    /// Votes that belong to no shown award, plus every vote ignored within one.
    public var ignoredVotes: [IgnoredVote]
    /// Rulings for awards that are not shown; rulings ignored within one are on the award.
    public var ignoredRulings: [AwardRuling]
}

public enum DesignAwards {
    public static func resolve(
        levels: [Level], entries: [Entry], settings: Settings, judges: [JudgeID], votes: [Vote],
        rulings: [AwardRuling]
    ) -> DesignAwardReport {
        let levelScopes: [(AwardScope<LevelID>, String)] =
            if settings.mergeLevels {
                [(.all, "All levels")]
            } else {
                levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }.compactMap { level in
                    level.id.map { (.only($0), level.name) }
                }
            }
        let bodyScopes: [(AwardScope<BodyType>, String)] =
            if settings.mergeBodyTypes {
                [(.all, "All body types")]
            } else {
                [(.only(.wood), "Wood Block"), (.only(.printed), "3D-Printed/CNC")]
            }
        let enabledLevelIDs = Set(levels.filter(\.enabled).compactMap(\.id))
        let candidates = entries.filter {
            $0.class == .official && $0.levelID.map(enabledLevelIDs.contains) == true
        }
        let judgeSet = Set(judges)
        var votesByKey: [AwardKey: [Vote]] = [:]
        for vote in votes { votesByKey[vote.key, default: []].append(vote) }
        var rulingByKey: [AwardKey: AwardRuling] = [:]
        for ruling in rulings { rulingByKey[ruling.key] = ruling }

        var awards: [DesignAwardResult] = []
        for (level, levelLabel) in levelScopes {
            for (body, bodyLabel) in bodyScopes {
                for award in DesignAward.allCases {
                    let key = AwardKey(award: award, level: level, bodyType: body)
                    let eligible = candidates.filter(key.admits).map(\.id).sorted()
                    guard !eligible.isEmpty else { continue }
                    awards.append(
                        result(
                            key: key, label: "\(levelLabel), \(bodyLabel)", eligible: eligible,
                            judges: judgeSet, votes: votesByKey[key] ?? [],
                            ruling: rulingByKey[key]))
                }
            }
        }

        let shown = Set(awards.map(\.key))
        let orphanVotes = votes.filter { !shown.contains($0.key) }.map {
            IgnoredVote(vote: $0, reason: .noSuchAward)
        }
        return DesignAwardReport(
            awards: awards,
            hasTooFewJudges: judges.count < DesignAwardReport.minimumJudges,
            ignoredVotes: orphanVotes + awards.flatMap(\.ignoredVotes),
            ignoredRulings: rulings.filter { !shown.contains($0.key) })
    }

    private static func result(
        key: AwardKey, label: String, eligible: [EntryID], judges: Set<JudgeID>, votes: [Vote],
        ruling: AwardRuling?
    ) -> DesignAwardResult {
        let eligibleSet = Set(eligible)
        var ignored: [IgnoredVote] = []
        var ballots: [JudgeID: EntryID] = [:]
        for vote in votes {
            if !judges.contains(vote.judge) {
                ignored.append(IgnoredVote(vote: vote, reason: .unknownJudge))
            } else if !eligibleSet.contains(vote.entry) {
                ignored.append(IgnoredVote(vote: vote, reason: .carNotEligible))
            } else {
                ballots[vote.judge] = vote.entry
            }
        }
        var tally: [EntryID: Int] = [:]
        for entry in ballots.values { tally[entry, default: 0] += 1 }

        var ignoredRuling: AwardRuling?
        let status: DesignAwardStatus
        if let ruling, eligibleSet.contains(ruling.entry) {
            status = .decided(winner: ruling.entry, basis: .ruling)
        } else {
            ignoredRuling = ruling
            let missing = judges.count - ballots.count
            if missing > 0 || judges.isEmpty {
                status = .awaitingVotes(missingJudges: missing)
            } else {
                let top = tally.values.max() ?? 0
                let leaders = tally.filter { $0.value == top }.keys.sorted()
                status =
                    leaders.count == 1
                    ? .decided(winner: leaders[0], basis: .votes) : .tied(leaders)
            }
        }
        return DesignAwardResult(
            key: key, groupLabel: label, eligible: eligible, tally: tally, status: status,
            ignoredVotes: ignored, ignoredRuling: ignoredRuling)
    }
}

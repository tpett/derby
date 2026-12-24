import DerbyCore
import DerbyEngine

struct JudgingBoard {
    struct LevelTab: Identifiable, Equatable {
        var scope: AwardScope<LevelID>
        var title: String
        var decided: Int
        var total: Int
        var id: AwardScope<LevelID> { scope }
        var isComplete: Bool { total > 0 && decided == total }
    }

    struct BodyTab: Identifiable, Equatable {
        var scope: AwardScope<BodyType>
        var title: String
        var id: AwardScope<BodyType> { scope }
    }

    struct Car: Identifiable, Equatable {
        var id: EntryID
        var number: Int?
        var label: String
    }

    struct Cell: Equatable {
        var judge: JudgeID
        var entry: EntryID?
    }

    struct Row: Identifiable, Equatable {
        var key: AwardKey
        var title: String
        var cells: [Cell]
        var eligible: [Car]
        var rulingChoices: [Car]
        var result: String
        var canRule: Bool
        var ruleBlocker: String?
        var canClearRuling: Bool
        var isDecided: Bool
        var id: AwardKey { key }
    }

    struct Group: Equatable {
        var label: String
        var rows: [Row]
        var decided: Int { rows.filter(\.isDecided).count }
        var summary: String { "\(decided) of \(rows.count) awards decided" }
    }

    struct Flag: Identifiable, Equatable {
        enum Kind: Equatable {
            case vote(JudgeID, AwardKey)
            case ruling(AwardKey)
        }

        var kind: Kind
        var message: String
        var id: String {
            switch kind {
            case .vote(let judge, let key): "vote-\(judge.rawValue)-\(key.hashValue)"
            case .ruling(let key): "ruling-\(key.hashValue)"
            }
        }
    }

    let judges: [JudgeSummary]
    let levelTabs: [LevelTab]
    let flags: [Flag]
    let judgeWarning: String?
    private let report: DesignAwardReport
    private let votes: [Vote]
    private let rulings: [AwardRuling]
    private let levelNames: [LevelID: String]
    private let cars: [EntryID: Car]

    init(_ snapshot: EngineSnapshot) {
        let judging = snapshot.judging
        report = judging.report
        judges = judging.judges
        votes = judging.votes
        rulings = judging.rulings
        levelNames = Dictionary(
            snapshot.levels.compactMap { level in level.id.map { ($0, level.name) } },
            uniquingKeysWith: { first, _ in first })
        cars = Dictionary(
            snapshot.roster.map { ($0.id, Car(id: $0.id, number: $0.carNumber, label: Self.label($0))) },
            uniquingKeysWith: { first, _ in first })
        judgeWarning =
            judging.report.hasTooFewJudges
            ? "Design awards need at least three judges. There are \(judging.judges.count)." : nil

        var order: [AwardScope<LevelID>] = []
        for award in judging.report.awards where !order.contains(award.key.level) {
            order.append(award.key.level)
        }
        let names = levelNames
        levelTabs = order.map { scope in
            let awards = judging.report.awards.filter { $0.key.level == scope }
            return LevelTab(
                scope: scope, title: Self.levelTitle(scope, names),
                decided: awards.filter(Self.isDecided).count, total: awards.count)
        }
        flags = Self.flags(for: judging, levelNames: names, cars: cars)
    }

    func bodyTabs(level: AwardScope<LevelID>) -> [BodyTab] {
        var seen: [AwardScope<BodyType>] = []
        for award in report.awards where award.key.level == level && !seen.contains(award.key.bodyType) {
            seen.append(award.key.bodyType)
        }
        return seen.map { BodyTab(scope: $0, title: Self.bodyTitle($0)) }
    }

    func resolve(
        level: AwardScope<LevelID>?, body: AwardScope<BodyType>?
    ) -> (level: AwardScope<LevelID>, body: AwardScope<BodyType>)? {
        guard let first = levelTabs.first else { return nil }
        let level = level.flatMap { wanted in levelTabs.first { $0.scope == wanted }?.scope } ?? first.scope
        let bodies = bodyTabs(level: level)
        guard let firstBody = bodies.first else { return nil }
        let body = body.flatMap { wanted in bodies.first { $0.scope == wanted }?.scope } ?? firstBody.scope
        return (level, body)
    }

    func group(level: AwardScope<LevelID>, body: AwardScope<BodyType>) -> Group? {
        let awards = report.awards.filter { $0.key.level == level && $0.key.bodyType == body }
        guard let first = awards.first else { return nil }
        return Group(label: first.groupLabel, rows: awards.map(row))
    }

    private func row(_ award: DesignAwardResult) -> Row {
        let ballots = Dictionary(
            votes.filter { $0.key == award.key }.map { ($0.judge, $0.entry) },
            uniquingKeysWith: { first, _ in first })
        let eligibleSet = Set(award.eligible)
        let cells = judges.map { judge in
            Cell(judge: judge.id, entry: ballots[judge.id].flatMap { eligibleSet.contains($0) ? $0 : nil })
        }
        let eligible = award.eligible.map(car).sorted(by: carOrder)
        var rulingChoices = eligible
        var decidedByRuling = false
        switch award.status {
        case .tied(let tied):
            let tiedSet = Set(tied)
            rulingChoices = eligible.filter { tiedSet.contains($0.id) }
        case .decided(_, .votes): break
        case .decided(_, .ruling): decidedByRuling = true
        case .awaitingVotes: break
        }
        let decidedByVotes = ballotsDecide(award)
        return Row(
            key: award.key, title: award.title, cells: cells, eligible: eligible,
            rulingChoices: rulingChoices, result: resultText(award, rulingChoices: rulingChoices),
            canRule: !decidedByVotes,
            ruleBlocker: decidedByVotes ? "The judges' votes already decided this award." : nil,
            canClearRuling: decidedByRuling || award.ignoredRuling != nil,
            isDecided: Self.isDecided(award))
    }

    /// The engine refuses a ruling once ballots alone pick a winner, whatever ruling already exists.
    private func ballotsDecide(_ award: DesignAwardResult) -> Bool {
        let counts = Array(award.tally.values)
        guard !judges.isEmpty, counts.reduce(0, +) == judges.count, let top = counts.max() else {
            return false
        }
        return counts.filter { $0 == top }.count == 1
    }

    private func resultText(_ award: DesignAwardResult, rulingChoices: [Car]) -> String {
        switch award.status {
        case .decided(let winner, .votes):
            let count = award.tally[winner] ?? 0
            return "\(car(winner).label) · \(count) \(count == 1 ? "vote" : "votes")"
        case .decided(let winner, .ruling):
            return "\(car(winner).label) · Race Judge ruling"
        case .tied:
            return "Tie: " + rulingChoices.map(\.label).joined(separator: ", ")
        case .awaitingVotes(let missing):
            if judges.isEmpty { return "Add judges to collect votes" }
            return "\(missing) \(missing == 1 ? "vote" : "votes") missing"
        }
    }

    private func car(_ id: EntryID) -> Car { cars[id] ?? Car(id: id, number: nil, label: "Unknown car") }

    private func carOrder(_ lhs: Car, _ rhs: Car) -> Bool {
        if lhs.number != rhs.number { return (lhs.number ?? .max) < (rhs.number ?? .max) }
        return lhs.id < rhs.id
    }

    private static func label(_ entry: Entry) -> String {
        entry.carNumber.map { "#\($0) \(entry.racerName)" } ?? entry.racerName
    }

    private static func isDecided(_ award: DesignAwardResult) -> Bool {
        if case .decided = award.status { return true }
        return false
    }

    private static func levelTitle(_ scope: AwardScope<LevelID>, _ names: [LevelID: String]) -> String {
        switch scope {
        case .all: "All levels"
        case .only(let id): names[id] ?? "Level"
        }
    }

    private static func bodyTitle(_ scope: AwardScope<BodyType>) -> String {
        switch scope {
        case .all: "All body types"
        case .only(.wood): "Wood Block"
        case .only(.printed): "3D-Printed/CNC"
        }
    }

    private static func flags(
        for judging: JudgingSnapshot, levelNames: [LevelID: String], cars: [EntryID: Car]
    ) -> [Flag] {
        let judgeNames = Dictionary(
            judging.judges.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        func award(_ key: AwardKey) -> String {
            "\(key.award.title) (\(levelTitle(key.level, levelNames)), \(bodyTitle(key.bodyType)))"
        }
        func carLabel(_ id: EntryID) -> String { cars[id]?.label ?? "an unknown car" }
        let votes = judging.report.ignoredVotes.map { ignored -> Flag in
            let vote = ignored.vote
            let who = judgeNames[vote.judge].map { "\($0)'s" } ?? "A removed judge's"
            let why =
                switch ignored.reason {
                case .carNotEligible: "the car is no longer in this group"
                case .unknownJudge: "that judge is no longer on the panel"
                case .noSuchAward: "this award is no longer offered"
                }
            return Flag(
                kind: .vote(vote.judge, vote.key),
                message: "\(who) vote for \(carLabel(vote.entry)) in \(award(vote.key)) is ignored: \(why).")
        }
        let loose = judging.report.ignoredRulings
        let inGroups = judging.report.awards.compactMap(\.ignoredRuling)
        let rulings = (loose + inGroups).map { ruling in
            Flag(
                kind: .ruling(ruling.key),
                message:
                    "The ruling for \(carLabel(ruling.entry)) in \(award(ruling.key)) is ignored: it no longer applies to this group."
            )
        }
        return votes + rulings
    }
}

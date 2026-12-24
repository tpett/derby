import Foundation
import Testing

@testable import DerbyCore

private let levels: [Level] = Level.defaults.enumerated().map { i, l in
    var l = l
    l.id = LevelID(Int64(i + 1))
    return l
}

private func car(
    _ id: Int64, level: Int64? = 1, body: BodyType = .wood, class cls: RacerClass = .official,
    withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: cls == .official ? level.map(LevelID.init) : nil, class: cls, bodyType: body,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 2) : nil)
}

private let foxesWood = AwardKey(
    award: .mostCreative, level: .only(LevelID(1)), bodyType: .only(.wood))
private let judges = [JudgeID(1), JudgeID(2), JudgeID(3)]

private func vote(_ judge: Int64, _ entry: Int64, key: AwardKey = foxesWood) -> Vote {
    Vote(judge: JudgeID(judge), key: key, entry: EntryID(entry))
}

private func resolve(
    entries: [Entry], settings: Settings = Settings(), judges: [JudgeID] = judges,
    votes: [Vote] = [], rulings: [AwardRuling] = []
) -> DesignAwardReport {
    DesignAwards.resolve(
        levels: levels, entries: entries, settings: settings, judges: judges, votes: votes,
        rulings: rulings)
}

private func foxes(_ report: DesignAwardReport) -> DesignAwardResult? {
    report.awards.first { $0.key == foxesWood }
}

private func fullField() -> [Entry] {
    var id: Int64 = 0
    return (1...5).flatMap { level in
        BodyType.allCases.map { body in
            id += 1
            return car(id, level: Int64(level), body: body)
        }
    }
}

@Suite struct DesignAwardGroupTests {
    @Test func fullSizeIsFortyAwards() {
        let report = resolve(entries: fullField())
        #expect(report.awards.count == 40)
        #expect(Set(report.awards.map(\.key)).count == 40)
    }

    @Test func mergingBodyTypesGivesTwentyWithCombinedLabels() {
        var s = Settings()
        s.mergeBodyTypes = true
        let report = resolve(entries: fullField(), settings: s)
        #expect(report.awards.count == 20)
        #expect(report.awards.first?.groupLabel == "Foxes, All body types")
    }

    @Test func mergingLevelsGivesEightWithCombinedLabels() {
        var s = Settings()
        s.mergeLevels = true
        let report = resolve(entries: fullField(), settings: s)
        #expect(report.awards.count == 8)
        #expect(Set(report.awards.map(\.groupLabel)) == ["All levels, Wood Block", "All levels, 3D-Printed/CNC"])
    }

    @Test func mergingBothGivesFour() {
        var s = Settings()
        s.mergeLevels = true
        s.mergeBodyTypes = true
        let report = resolve(entries: fullField(), settings: s)
        #expect(report.awards.map(\.key.award) == DesignAward.allCases)
        #expect(report.awards.allSatisfy { $0.groupLabel == "All levels, All body types" })
        #expect(report.awards.allSatisfy { $0.eligible.count == 10 })
    }

    @Test func awardTitles() {
        #expect(
            DesignAward.allCases.map(\.title) == [
                "Most Creative", "Most Patriotic", "Most Realistic", "Most Trail Life-Like",
            ])
    }

    @Test func groupWithNoEligibleCarIsHidden() {
        let report = resolve(entries: [car(1, level: 1, body: .wood)])
        #expect(report.awards.count == 4)
        #expect(report.awards.allSatisfy { $0.key.level == .only(LevelID(1)) && $0.key.bodyType == .only(.wood) })
    }

    @Test func disabledLevelsHaveNoAwards() {
        var ls = levels
        ls[0].enabled = false
        let report = DesignAwards.resolve(
            levels: ls, entries: [car(1)], settings: Settings(), judges: judges, votes: [],
            rulings: [])
        #expect(report.awards.isEmpty)
    }

    @Test func mergedGroupDrawsFromEveryMergedCell() {
        var s = Settings()
        s.mergeLevels = true
        let report = resolve(
            entries: [car(1, level: 1), car(2, level: 4), car(3, level: 2, body: .printed)],
            settings: s)
        let wood = report.awards.first {
            $0.key.award == .mostCreative && $0.key.bodyType == .only(.wood)
        }
        #expect(Set(wood?.eligible ?? []) == [EntryID(1), EntryID(2)])
    }

    @Test func openCarsAreNeverEligible() {
        let report = resolve(entries: [car(1, class: .open), car(2)])
        #expect(foxes(report)?.eligible == [EntryID(2)])
        let onlyOpen = resolve(entries: [car(1, class: .open)])
        #expect(onlyOpen.awards.isEmpty)
    }

    @Test func withdrawnAndRemovedOfficialCarsAreEligible() {
        let report = resolve(entries: [car(1, withdrawn: true), car(2, removed: true)])
        #expect(Set(foxes(report)?.eligible ?? []) == [EntryID(1), EntryID(2)])
    }

    @Test func withdrawnOfficialCarCanWin() {
        let report = resolve(
            entries: [car(1, withdrawn: true), car(2)],
            votes: [vote(1, 1), vote(2, 1), vote(3, 2)])
        #expect(foxes(report)?.status == .decided(winner: EntryID(1), basis: .votes))
    }
}

@Suite struct DesignAwardVotingTests {
    let two = [car(1), car(2)]

    @Test func noVotesAwaitsEveryJudge() {
        #expect(foxes(resolve(entries: two))?.status == .awaitingVotes(missingJudges: 3))
    }

    @Test func partialVotesAreNotDecidedEvenWithLeader() {
        let r = resolve(entries: two, votes: [vote(1, 1), vote(2, 1)])
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 1))
    }

    @Test func allVotedWithUniqueMaxDecides() {
        let r = resolve(entries: two, votes: [vote(1, 1), vote(2, 2), vote(3, 2)])
        #expect(foxes(r)?.status == .decided(winner: EntryID(2), basis: .votes))
        #expect(foxes(r)?.tally == [EntryID(1): 1, EntryID(2): 2])
    }

    @Test func tieIsNotDecided() {
        let three = two + [car(3)]
        let r = resolve(entries: three, votes: [vote(1, 1), vote(2, 2), vote(3, 3)])
        #expect(foxes(r)?.status == .tied([EntryID(1), EntryID(2), EntryID(3)]))
    }

    @Test func evenJudgePanelTie() {
        let r = resolve(
            entries: two, judges: [JudgeID(1), JudgeID(2)], votes: [vote(1, 1), vote(2, 2)])
        #expect(foxes(r)?.status == .tied([EntryID(1), EntryID(2)]))
    }

    @Test func singleEligibleCarStillNeedsVotes() {
        let one = [car(1)]
        #expect(foxes(resolve(entries: one))?.status == .awaitingVotes(missingJudges: 3))
        let r = resolve(entries: one, votes: [vote(1, 1), vote(2, 1), vote(3, 1)])
        #expect(foxes(r)?.status == .decided(winner: EntryID(1), basis: .votes))
    }

    @Test func voteForCarOutsideGroupIsIgnoredAndFlagged() {
        let entries = [car(1), car(2), car(3, level: 2)]
        let stray = vote(3, 3)
        let r = resolve(entries: entries, votes: [vote(1, 1), vote(2, 1), stray])
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 1))
        #expect(foxes(r)?.ignoredVotes == [IgnoredVote(vote: stray, reason: .carNotEligible)])
        #expect(r.ignoredVotes.contains(IgnoredVote(vote: stray, reason: .carNotEligible)))
    }

    @Test func voteIsIgnoredWhenCarChangesBodyType() {
        let moved = [car(1), car(2, body: .printed)]
        let stray = vote(3, 2)
        let r = resolve(entries: moved, votes: [vote(1, 1), vote(2, 1), stray])
        #expect(foxes(r)?.tally == [EntryID(1): 2])
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 1))
        #expect(foxes(r)?.ignoredVotes == [IgnoredVote(vote: stray, reason: .carNotEligible)])
    }

    @Test func votesCastBeforeMergingLevelsAreFlaggedNotCounted() {
        var s = Settings()
        s.mergeLevels = true
        let old = [vote(1, 1), vote(2, 1)]
        let r = resolve(entries: two, settings: s, votes: old)
        let merged = AwardKey(award: .mostCreative, level: .all, bodyType: .only(.wood))
        let award = r.awards.first { $0.key == merged }
        #expect(award?.tally.isEmpty == true)
        #expect(award?.status == .awaitingVotes(missingJudges: 3))
        #expect(Set(r.ignoredVotes) == Set(old.map { IgnoredVote(vote: $0, reason: .noSuchAward) }))
    }

    @Test func votesCastWhileMergedAreFlaggedAfterUnmerging() {
        let merged = AwardKey(award: .mostCreative, level: .all, bodyType: .only(.wood))
        let old = [vote(1, 1, key: merged), vote(2, 1, key: merged)]
        let r = resolve(entries: two, votes: old)
        #expect(foxes(r)?.tally.isEmpty == true)
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 3))
        #expect(Set(r.ignoredVotes) == Set(old.map { IgnoredVote(vote: $0, reason: .noSuchAward) }))
    }

    @Test func duplicateBallotFromOneJudgeCountsOnce() {
        let r = resolve(entries: two, votes: [vote(1, 1), vote(1, 2), vote(1, 2)])
        #expect(foxes(r)?.tally.values.reduce(0, +) == 1)
        #expect(foxes(r)?.tally == [EntryID(2): 1])
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 2))
    }

    @Test func voteForOpenCarOrMovedCarIsIgnored() {
        let entries = [car(1), car(2, class: .open)]
        let r = resolve(entries: entries, votes: [vote(1, 1), vote(2, 2), vote(3, 1)])
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 1))
        #expect(foxes(r)?.ignoredVotes.count == 1)
    }

    @Test func voteForUnknownCarIsIgnored() {
        let r = resolve(entries: two, votes: [vote(1, 99)])
        #expect(foxes(r)?.ignoredVotes.count == 1)
    }

    @Test func voteFromUnknownJudgeIsIgnored() {
        let v = vote(9, 1)
        let r = resolve(entries: two, votes: [v])
        #expect(foxes(r)?.tally.isEmpty == true)
        #expect(foxes(r)?.ignoredVotes == [IgnoredVote(vote: v, reason: .unknownJudge)])
    }

    @Test func votesForAHiddenAwardAreFlagged() {
        let hidden = AwardKey(award: .mostCreative, level: .only(LevelID(2)), bodyType: .only(.wood))
        let v = vote(1, 1, key: hidden)
        let r = resolve(entries: two, votes: [v])
        #expect(r.ignoredVotes == [IgnoredVote(vote: v, reason: .noSuchAward)])
    }

    @Test func votesAreScopedToTheirAward() {
        let patriotic = AwardKey(
            award: .mostPatriotic, level: .only(LevelID(1)), bodyType: .only(.wood))
        let r = resolve(entries: two, votes: [vote(1, 1, key: patriotic)])
        #expect(foxes(r)?.tally.isEmpty == true)
    }

    @Test func mergedAwardUsesAllSentinelKey() {
        var s = Settings()
        s.mergeLevels = true
        s.mergeBodyTypes = true
        let key = AwardKey(award: .mostRealistic, level: .all, bodyType: .all)
        let entries = [car(1, level: 1), car(2, level: 3, body: .printed)]
        let r = resolve(
            entries: entries, settings: s,
            votes: [vote(1, 2, key: key), vote(2, 2, key: key), vote(3, 1, key: key)])
        let a = r.awards.first { $0.key == key }
        #expect(a?.status == .decided(winner: EntryID(2), basis: .votes))
    }

    @Test func fewerThanThreeJudgesWarnsButDoesNotBlock() {
        let r = resolve(
            entries: two, judges: [JudgeID(1), JudgeID(2)], votes: [vote(1, 1), vote(2, 1)])
        #expect(r.hasTooFewJudges)
        #expect(foxes(r)?.status == .decided(winner: EntryID(1), basis: .votes))
        #expect(!resolve(entries: two).hasTooFewJudges)
    }

    @Test func noJudgesNeverDecidesByVotes() {
        let r = resolve(entries: two, judges: [])
        #expect(r.hasTooFewJudges)
        #expect(foxes(r)?.status == .awaitingVotes(missingJudges: 0))
    }
}

@Suite struct DesignAwardRulingTests {
    let three = [car(1), car(2), car(3)]

    @Test func rulingDecidesATie() {
        let r = resolve(
            entries: three, votes: [vote(1, 1), vote(2, 2), vote(3, 3)],
            rulings: [AwardRuling(key: foxesWood, entry: EntryID(2))])
        #expect(foxes(r)?.status == .decided(winner: EntryID(2), basis: .ruling))
    }

    @Test func rulingDecidesWhenVotesMissing() {
        let r = resolve(
            entries: three, rulings: [AwardRuling(key: foxesWood, entry: EntryID(3))])
        #expect(foxes(r)?.status == .decided(winner: EntryID(3), basis: .ruling))
    }

    @Test func rulingWinsOverVoteMajority() {
        let r = resolve(
            entries: three, votes: [vote(1, 1), vote(2, 1), vote(3, 1)],
            rulings: [AwardRuling(key: foxesWood, entry: EntryID(2))])
        #expect(foxes(r)?.status == .decided(winner: EntryID(2), basis: .ruling))
    }

    @Test(arguments: ["moved", "open", "unknown"])
    func rulingForCarNoLongerEligibleIsIgnoredAndFlagged(kind: String) {
        var entries = three
        let ruledID: Int64
        switch kind {
        case "moved":
            entries[2] = car(3, level: 2)
            ruledID = 3
        case "open":
            entries[2] = car(3, class: .open)
            ruledID = 3
        default: ruledID = 99
        }
        let ruling = AwardRuling(key: foxesWood, entry: EntryID(ruledID))
        let r = resolve(entries: entries, votes: [vote(1, 1), vote(2, 1), vote(3, 1)], rulings: [ruling])
        #expect(foxes(r)?.status == .decided(winner: EntryID(1), basis: .votes))
        #expect(foxes(r)?.ignoredRuling == ruling)
    }

    @Test func rulingHoldsForWithdrawnOfficialCar() {
        let r = resolve(
            entries: [car(1), car(2, withdrawn: true)],
            rulings: [AwardRuling(key: foxesWood, entry: EntryID(2))])
        #expect(foxes(r)?.status == .decided(winner: EntryID(2), basis: .ruling))
        #expect(foxes(r)?.ignoredRuling == nil)
    }

    @Test func directWinnerNeedsNoVotes() {
        let r = resolve(
            entries: [car(1)], judges: [],
            rulings: [AwardRuling(key: foxesWood, entry: EntryID(1))])
        #expect(foxes(r)?.status == .decided(winner: EntryID(1), basis: .ruling))
    }

    @Test func rulingForAHiddenAwardIsReported() {
        let hidden = AwardKey(award: .mostCreative, level: .only(LevelID(2)), bodyType: .only(.wood))
        let ruling = AwardRuling(key: hidden, entry: EntryID(1))
        let r = resolve(entries: [car(1)], rulings: [ruling])
        #expect(r.ignoredRulings == [ruling])
    }

    @Test func aCarMayWinSeveralAwards() {
        let rulings = DesignAward.allCases.map {
            AwardRuling(
                key: AwardKey(award: $0, level: .only(LevelID(1)), bodyType: .only(.wood)),
                entry: EntryID(1))
        }
        let r = resolve(entries: [car(1)], rulings: rulings)
        #expect(r.awards.allSatisfy { $0.status == .decided(winner: EntryID(1), basis: .ruling) })
    }
}

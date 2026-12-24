import DerbyCore
import XCTest

@testable import DerbyApp

final class DesignAwardGroupsTests: XCTestCase {
    private let levels = [
        Level(id: foxesLevel, name: "Foxes", sortOrder: 0),
        Level(id: hawksLevel, name: "Hawks", sortOrder: 1),
    ]
    private let judges = [JudgeID(1), JudgeID(2), JudgeID(3)]

    private func key(
        _ award: DesignAward, _ level: LevelID, _ body: BodyType = .wood
    ) -> AwardKey {
        AwardKey(award: award, level: .only(level), bodyType: .only(body))
    }

    private func report(
        entries: [Entry], settings: Settings = Settings(), votes: [Vote] = [],
        rulings: [AwardRuling] = []
    ) -> DesignAwardReport {
        DesignAwards.resolve(
            levels: levels, entries: entries, settings: settings, judges: judges, votes: votes,
            rulings: rulings)
    }

    private func unanimous(_ key: AwardKey, _ entry: Int64) -> [Vote] {
        judges.map { Vote(judge: $0, key: key, entry: EntryID(entry)) }
    }

    func testOnlyDecidedAwardsAreShown() {
        let entries = [car(1, level: hawksLevel), car(2, level: hawksLevel)]
        let votes = unanimous(key(.mostCreative, hawksLevel), 1)
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: votes))
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].awards, [DecidedAward(title: "Most Creative", winner: EntryID(1))])
        XCTAssertEqual(groups[0].label, "Hawks, Wood Block")
        XCTAssertEqual(groups[0].undecidedCount, 3)
    }

    func testTiedAndAwaitingAwardsAreNotShown() {
        let entries = [car(1), car(2), car(3)]
        let tied = [
            Vote(judge: JudgeID(1), key: key(.mostPatriotic, hawksLevel), entry: EntryID(1)),
            Vote(judge: JudgeID(2), key: key(.mostPatriotic, hawksLevel), entry: EntryID(2)),
            Vote(judge: JudgeID(3), key: key(.mostPatriotic, hawksLevel), entry: EntryID(3)),
        ]
        let partial = [Vote(judge: JudgeID(1), key: key(.mostRealistic, hawksLevel), entry: EntryID(1))]
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: tied + partial))
        XCTAssertEqual(groups.flatMap(\.awards), [])
        XCTAssertEqual(groups[0].undecidedCount, 4)
    }

    func testRulingDecidesATie() {
        let entries = [car(1), car(2)]
        let k = key(.mostPatriotic, hawksLevel)
        let votes = [
            Vote(judge: JudgeID(1), key: k, entry: EntryID(1)),
            Vote(judge: JudgeID(2), key: k, entry: EntryID(2)),
            Vote(judge: JudgeID(3), key: k, entry: EntryID(2)),
        ]
        let groups = DesignAwardGroups.groups(
            report: report(entries: entries, votes: votes, rulings: [AwardRuling(key: k, entry: EntryID(1))]))
        XCTAssertEqual(groups[0].awards.map(\.winner), [EntryID(1)])
    }

    func testAwardsKeepTheFixedAwardOrder() {
        let entries = [car(1)]
        let votes = unanimous(key(.mostTrailLifeLike, hawksLevel), 1) + unanimous(key(.mostCreative, hawksLevel), 1)
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: votes))
        XCTAssertEqual(groups[0].awards.map(\.title), ["Most Creative", "Most Trail Life-Like"])
    }

    func testGroupsFollowLevelThenBodyTypeOrder() {
        let entries = [
            car(1, level: foxesLevel, body: .printed), car(2, level: foxesLevel, body: .wood),
            car(3, level: hawksLevel, body: .wood),
        ]
        let groups = DesignAwardGroups.groups(report: report(entries: entries))
        XCTAssertEqual(
            groups.map(\.label),
            ["Foxes, Wood Block", "Foxes, 3D-Printed/CNC", "Hawks, Wood Block"])
    }

    func testMergedLevelsAndBodyTypesGiveOneCombinedGroup() {
        var settings = Settings()
        settings.mergeLevels = true
        settings.mergeBodyTypes = true
        let entries = [car(1, level: foxesLevel), car(2, level: hawksLevel, body: .printed)]
        let k = AwardKey(award: .mostCreative, level: .all, bodyType: .all)
        let groups = DesignAwardGroups.groups(
            report: report(entries: entries, settings: settings, votes: unanimous(k, 2)))
        XCTAssertEqual(groups.map(\.label), ["All levels, All body types"])
        XCTAssertEqual(groups[0].awards.map(\.winner), [EntryID(2)])
    }

    func testOpenClassCarsGetNoGroup() {
        let groups = DesignAwardGroups.groups(report: report(entries: [car(1, racerClass: .open)]))
        XCTAssertEqual(groups, [])
    }

    func testWarningListsEveryUndecidedAward() {
        let entries = [car(1)]
        let votes = unanimous(key(.mostCreative, hawksLevel), 1)
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: votes))
        let warning = DesignAwardsWarning.check(groups: groups)
        XCTAssertEqual(
            warning?.omitted,
            [
                OmittedAward(groupLabel: "Hawks, Wood Block", title: "Most Patriotic"),
                OmittedAward(groupLabel: "Hawks, Wood Block", title: "Most Realistic"),
                OmittedAward(groupLabel: "Hawks, Wood Block", title: "Most Trail Life-Like"),
            ])
        XCTAssertEqual(
            warning?.message,
            "3 design awards are undecided and will be left out: Hawks, Wood Block: Most Patriotic, Most Realistic, Most Trail Life-Like."
        )
    }

    func testNoWarningWhenEveryAwardIsDecided() {
        let entries = [car(1)]
        let votes = DesignAward.allCases.flatMap { unanimous(key($0, hawksLevel), 1) }
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: votes))
        XCTAssertNil(DesignAwardsWarning.check(groups: groups))
    }

    func testWarningSingularForOneAward() {
        let entries = [car(1)]
        let votes = DesignAward.allCases.dropLast().flatMap { unanimous(key($0, hawksLevel), 1) }
        let groups = DesignAwardGroups.groups(report: report(entries: entries, votes: Array(votes)))
        XCTAssertEqual(
            DesignAwardsWarning.check(groups: groups)?.message,
            "1 design award is undecided and will be left out: Hawks, Wood Block: Most Trail Life-Like.")
    }
}

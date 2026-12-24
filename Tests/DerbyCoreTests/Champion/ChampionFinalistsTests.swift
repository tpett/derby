import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)
private let hawks = LevelID(2)
private let lions = LevelID(3)

private let levels = [
    Level(id: foxes, name: "Foxes", sortOrder: 0),
    Level(id: hawks, name: "Hawks", sortOrder: 1),
    Level(id: lions, name: "Lions", sortOrder: 2),
]

private func settings(finalists: Int = 1, lanes: Int = 4, awards: Int = 3) -> Settings {
    var s = Settings()
    s.awardsPerLevel = awards
    s.finalistsPerLevel = finalists
    s.laneCount = lanes
    return s
}

private func entry(
    _ id: Int64, level: LevelID?, class cls: RacerClass = .official, checkedIn: Bool = true,
    withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: level, class: cls, bodyType: .wood, checkedIn: checkedIn,
        weight: Weight(hundredths: 400), inspection: .passed,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
}

private struct Field {
    var entries: [Entry] = []
    var runs: [Run] = []
    var heats: [Heat] = []
    var rounds: [RunOffRound] = []
    var lineups: [HeatLineup] = []

    mutating func add(
        _ id: Int64, _ level: LevelID?, time: Int? = nil, laneTimes: [Int?]? = nil,
        voided: Bool = false, class cls: RacerClass = .official, withdrawn: Bool = false,
        removed: Bool = false, checkedIn: Bool = true
    ) {
        entries.append(
            entry(
                id, level: level, class: cls, checkedIn: checkedIn, withdrawn: withdrawn,
                removed: removed))
        let times = laneTimes ?? (time.map { [Int?](repeating: $0, count: 4) } ?? [])
        for (i, t) in times.enumerated() {
            let heatID = Int(id) * 10 + i
            let heat = Heat(id: heatID, sequence: heatID, status: voided && i == 0 ? .voided : .done)
            heats.append(heat)
            if voided && i == 0 {
                lineups.append(HeatLineup(heat: heat, groupKey: "official", lanes: [EntryID(id)]))
            }
            runs.append(
                Run(
                    heatID: heatID, attempt: 1, lane: i + 1, entryID: EntryID(id), timeUs: t,
                    outcome: t == nil ? .dnf : .finished, acceptedAt: 1))
        }
    }

    mutating func addSkippedVoidedHeat(_ id: Int, lanes: [Int64?]) {
        let heat = Heat(id: id, sequence: id, status: .voided)
        heats.append(heat)
        lineups.append(
            HeatLineup(heat: heat, groupKey: "official", lanes: lanes.map { $0.map(EntryID.init) }))
    }

    mutating func addRunOff(_ heatID: Int, times: [Int64: Int]) {
        heats.append(Heat(id: heatID, stage: .runoff, sequence: 900 + heatID, status: .done))
        var lane = 1
        for (id, t) in times.sorted(by: { $0.key < $1.key }) {
            runs.append(
                Run(
                    heatID: heatID, attempt: 1, lane: lane, entryID: EntryID(id), timeUs: t,
                    outcome: .finished, acceptedAt: 2))
            lane += 1
        }
        rounds.append(
            RunOffRound(tied: Set(times.keys.map(EntryID.init)), heatIDs: [heatID]))
    }

    func select(_ s: Settings = settings(), levels lv: [Level] = levels) -> FinalistSelection {
        Champion.finalists(
            entries: entries, levels: lv, runs: runs, heats: heats, lineups: lineups, runOffs: rounds,
            settings: s)
    }
}

private func ids(_ s: FinalistSelection) -> [Int64] { s.finalists.map(\.entry.rawValue) }

private func threeLevelField() -> Field {
    var f = Field()
    for (offset, level) in [foxes, hawks, lions].enumerated() {
        let base = Int64(offset * 10)
        f.add(base + 1, level, time: 3_000_000)
        f.add(base + 2, level, time: 3_100_000)
        f.add(base + 3, level, time: 3_200_000)
        f.add(base + 4, level, time: 3_300_000)
    }
    return f
}

@Suite struct ChampionFinalistsTests {
    @Test(arguments: 1...3)
    func takesTopNOfEachLevelInLevelOrder(n: Int) {
        let selection = threeLevelField().select(settings(finalists: n))
        let expected = [0, 10, 20].flatMap { base in (1...n).map { Int64(base + $0) } }
        #expect(ids(selection) == expected)
        #expect(selection.finalists.map(\.place) == [0, 0, 0].flatMap { _ in Array(1...n) })
        #expect(selection.unsettled.isEmpty)
        #expect(!selection.needsConfirmation)
    }

    @Test func levelsFollowSortOrderNotDeclarationOrder() {
        let reversed = [
            Level(id: foxes, name: "Foxes", sortOrder: 2),
            Level(id: hawks, name: "Hawks", sortOrder: 1),
            Level(id: lions, name: "Lions", sortOrder: 0),
        ]
        #expect(ids(threeLevelField().select(levels: reversed)) == [21, 11, 1])
    }

    @Test func aLevelWithFewerCarsSendsWhatItHas() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, hawks, time: 3_000_000)
        f.add(3, hawks, time: 3_100_000)
        let selection = f.select(settings(finalists: 3))
        #expect(ids(selection) == [1, 2, 3])
        #expect(selection.levelsWithoutFinalists == [lions])
    }

    @Test func noRankedCarsGivesNoFinalistsAndNoLevelBlocksIt() {
        let selection = Field().select(settings(finalists: 2))
        #expect(selection.finalists.isEmpty)
        #expect(selection.levelsWithoutFinalists == [foxes, hawks, lions])
        #expect(selection.unsettled.isEmpty)
    }

    @Test func selectionDoesNotDependOnInputOrder() {
        let f = threeLevelField()
        var g = f
        g.entries.reverse()
        g.runs.reverse()
        g.heats.reverse()
        #expect(f.select(settings(finalists: 2)) == g.select(settings(finalists: 2)))
    }

    @Test func openCarsAreNeverFinalists() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, nil, time: 1_000_000, class: .open)
        f.add(3, foxes, time: 1_000_000, class: .open)
        #expect(ids(f.select(settings(finalists: 3))) == [1])
    }

    @Test func withdrawnRemovedAndDisabledLevelCarsAreSkipped() {
        var f = Field()
        f.add(1, foxes, time: 1_000_000, withdrawn: true)
        f.add(2, foxes, time: 1_000_000, removed: true)
        f.add(3, foxes, time: 3_000_000)
        f.add(4, hawks, time: 1_000_000)
        var lv = levels
        lv[1].enabled = false
        #expect(ids(f.select(settings(finalists: 3), levels: lv)) == [3])
    }

    @Test func aRunOffWinnerReplacesTheTiedCarsAtTheCut() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_000_000)
        f.add(3, foxes, time: 3_500_000)
        let before = f.select()
        #expect(Set(ids(before)) == [1, 2])
        #expect(before.unsettled == [UnsettledLevel(level: foxes, reasons: [.tied])])

        f.addRunOff(1, times: [1: 3_100_000, 2: 3_050_000])
        let after = f.select()
        #expect(ids(after) == [2])
        #expect(after.unsettled.isEmpty)
    }

    @Test func aStaleRunOffDoesNotSettleAChangedTie() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_000_000)
        f.add(3, foxes, time: 3_000_000)
        f.addRunOff(1, times: [1: 3_100_000, 2: 3_050_000])
        #expect(Set(ids(f.select())) == [1, 2, 3])
        #expect(f.select().unsettled.map(\.reasons) == [[.tied]])
    }

    @Test func aTieSpanningTheCutIsUnsettledButEveryTiedCarStaysIn() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.add(3, foxes, time: 3_100_000)
        let selection = f.select(settings(finalists: 2, awards: 1))
        #expect(Set(ids(selection)) == [1, 2, 3])
        #expect(selection.unsettled == [UnsettledLevel(level: foxes, reasons: [.tied])])
        #expect(selection.needsConfirmation)
    }

    @Test func aTieInsideTheCutBeyondAwardPlacesIsSettled() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.add(3, foxes, time: 3_100_000)
        #expect(f.select(settings(finalists: 3, awards: 1)).unsettled.isEmpty)
    }

    @Test func aTieBelowTheCutAndAwardPlacesIsSettled() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.add(3, foxes, time: 3_100_000)
        #expect(f.select(settings(finalists: 1, awards: 1)).unsettled.isEmpty)
    }

    @Test func anAwardTieInsideTheCutNeedsConfirmation() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_000_000)
        f.add(3, foxes, time: 3_100_000)
        let selection = f.select(settings(finalists: 2, awards: 3))
        #expect(selection.unsettled == [UnsettledLevel(level: foxes, reasons: [.tied])])
        #expect(ids(selection) == [1, 2])
    }

    @Test func anAwardTieBelowTheCutNeedsConfirmation() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.add(3, foxes, time: 3_100_000)
        let selection = f.select(settings(finalists: 1, awards: 3))
        #expect(selection.unsettled == [UnsettledLevel(level: foxes, reasons: [.tied])])
        #expect(ids(selection) == [1])
    }

    @Test func aRunOffSettlingAnAwardTieClearsTheFlag() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.add(3, foxes, time: 3_100_000)
        f.addRunOff(1, times: [2: 3_000_000, 3: 3_200_000])
        #expect(f.select(settings(finalists: 1, awards: 3)).unsettled.isEmpty)
    }

    @Test func aCompletedWinnerWhoseCheckInIsLaterCorrectedStaysAFinalist() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000)
        f.entries[0].weight = Weight(hundredths: 900)
        f.entries[1].checkedIn = false
        let selection = f.select(settings(finalists: 1))
        #expect(ids(selection) == [1])
        #expect(selection.unsettled.isEmpty)
    }

    @Test func aCarWithNoFinishedRunIsNeverAFinalist() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, checkedIn: false)
        #expect(ids(f.select(settings(finalists: 3))) == [1])
    }

    @Test func aSkippedVoidedHeatWithoutRunsFlagsItsLevel() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, hawks, time: 3_000_000)
        f.addSkippedVoidedHeat(500, lanes: [2, nil, nil, nil])
        let selection = f.select()
        #expect(selection.unsettled == [UnsettledLevel(level: hawks, reasons: [.voided])])
    }

    @Test func aVoidedMixedHeatFlagsEveryLevelItSeats() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, hawks, time: 3_000_000)
        f.add(3, lions, time: 3_000_000)
        f.addSkippedVoidedHeat(500, lanes: [1, 3, nil, nil])
        #expect(f.select().unsettled.map(\.level) == [foxes, lions])
    }

    @Test func aVoidedHeatWithoutALineupAndNotCountingOrNotMainIsIgnored() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        let runOff = Heat(id: 501, stage: .runoff, sequence: 501, status: .voided)
        let oneOff = Heat(id: 502, kind: .oneOff, sequence: 502, counts: false, status: .voided)
        f.lineups.append(HeatLineup(heat: runOff, groupKey: "official", lanes: [EntryID(1)]))
        f.lineups.append(HeatLineup(heat: oneOff, groupKey: "official", lanes: [EntryID(1)]))
        #expect(f.select().unsettled.isEmpty)
    }

    @Test(arguments: [0, -1])
    func aFinalistCountOutsideTheRulesSendsNobody(count: Int) {
        let selection = threeLevelField().select(settings(finalists: count))
        #expect(selection.finalists.isEmpty)
        #expect(selection.levelsWithoutFinalists == [foxes, hawks, lions])
    }

    @Test func aCarStillMissingALaneMakesItsLevelUnfinished() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, laneTimes: [3_000_000, 3_000_000])
        f.add(3, hawks, time: 3_000_000)
        let selection = f.select()
        #expect(selection.unsettled == [UnsettledLevel(level: foxes, reasons: [.unfinished])])
        #expect(ids(selection) == [1, 3])
        #expect(selection.needsConfirmation)
    }

    @Test func aCarWithUnfinishedRunsOnEveryLaneIsStillSettled() {
        var f = Field()
        f.add(1, foxes, laneTimes: [nil, nil, 3_000_000, 3_000_000])
        f.add(2, foxes, time: 3_000_000)
        #expect(f.select().unsettled.isEmpty)
    }

    @Test func carsNotScheduledDoNotMakeALevelUnfinished() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, checkedIn: false)
        f.add(3, foxes, withdrawn: true)
        #expect(f.select().unsettled.isEmpty)
    }

    @Test func aVoidedHeatMakesTheLevelUnsettled() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_100_000, voided: true)
        let selection = f.select()
        let reasons = selection.unsettled.first { $0.level == foxes }?.reasons ?? []
        #expect(reasons.contains(.voided))
        #expect(selection.needsConfirmation)
    }

    @Test func aVoidedRunOffOrChampionHeatDoesNotUnsettleALevel() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.heats.append(Heat(id: 700, stage: .runoff, sequence: 700, status: .voided))
        f.runs.append(
            Run(
                heatID: 700, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 1,
                outcome: .finished, acceptedAt: 3))
        #expect(f.select().unsettled.isEmpty)
    }

    @Test func unsettledReasonsCombineInDeclaredOrderPerLevel() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, foxes, time: 3_000_000, voided: true)
        f.add(3, foxes, laneTimes: [3_000_000])
        f.add(4, foxes, time: 3_000_000)
        let selection = f.select()
        #expect(
            selection.unsettled == [
                UnsettledLevel(level: foxes, reasons: [.unfinished, .voided, .tied])
            ])
    }

    @Test func unsettledLevelsFollowLevelOrder() {
        var f = Field()
        f.add(1, lions, laneTimes: [3_000_000])
        f.add(2, foxes, laneTimes: [3_000_000])
        #expect(f.select().unsettled.map(\.level) == [foxes, lions])
    }

    @Test func unsettledLevelsStillSendTheirFinalists() {
        var f = Field()
        f.add(1, foxes, laneTimes: [3_000_000])
        #expect(ids(f.select()) == [1])
    }

    @Test(arguments: [(0, true), (1, true), (2, true), (3, false)])
    func smallFinalWarnsWhenFewerLevelsHaveCars(populated: Int, small: Bool) {
        var f = Field()
        for (index, level) in [foxes, hawks, lions].prefix(populated).enumerated() {
            f.add(Int64(index + 1), level, time: 3_000_000)
        }
        let selection = f.select()
        #expect(selection.isSmallFinal == small)
        #expect(selection.finalistCount == populated)
    }

    @Test func manyFinalistsFromOneLevelStillWarnWhenOtherLevelsHaveNoCars() {
        var f = Field()
        for i in 0..<3 { f.add(Int64(i + 1), foxes, time: 3_000_000 + i * 10_000) }
        #expect(f.select(settings(finalists: 3)).isSmallFinal)
    }

    @Test func disabledLevelsDoNotCountTowardTheSmallFinalWarning() {
        var f = Field()
        f.add(1, foxes, time: 3_000_000)
        f.add(2, hawks, time: 3_000_000)
        let lv = [levels[0], levels[1], Level(id: lions, name: "Lions", sortOrder: 2, enabled: false)]
        #expect(!f.select(levels: lv).isSmallFinal)
    }
}

@Suite struct ChampionPlanTests {
    private func finalists(_ n: Int) -> [Finalist] {
        (1...max(n, 1)).prefix(n).map { Finalist(entry: EntryID(Int64($0)), level: foxes, place: 1) }
    }

    @Test(arguments: 2...4)
    func fiveFinalistsMakeFiveHeatsOnAnyLaneCount(lanes: Int) throws {
        let heats = try Champion.plan(finalists: finalists(5), laneCount: lanes, seed: 7)
        #expect(heats.count == 5)
    }

    @Test(arguments: 2...4, 1...6)
    func everyFinalistRunsEveryLaneOnce(lanes: Int, count: Int) throws {
        let heats = try Champion.plan(finalists: finalists(count), laneCount: lanes, seed: 3)
        #expect(heats.count == max(count, lanes))
        for car in 1...count {
            let laneUse = heats.flatMap { heat in
                heat.lanes.enumerated().compactMap { $1 == EntryID(Int64(car)) ? $0 : nil }
            }
            #expect(laneUse.sorted() == Array(0..<lanes))
        }
    }

    @Test func heatsAreChampionStageCountingScheduledAndSequenced() throws {
        let heats = try Champion.plan(
            finalists: finalists(3), laneCount: 4, seed: 1, firstSequence: 40)
        #expect(heats.map(\.sequence) == [40, 41, 42, 43])
        #expect(heats.allSatisfy { $0.stage == .champion && $0.counts && $0.kind == .scheduled })
        #expect(Set(heats.map(\.groupKey)) == ["champion"])
    }

    @Test func planDoesNotDependOnFinalistOrder() throws {
        let a = finalists(5)
        let b = Array(a.reversed())
        #expect(
            try Champion.plan(finalists: a, laneCount: 4, seed: 9)
                == Champion.plan(finalists: b, laneCount: 4, seed: 9))
    }

    @Test func noFinalistsPlanNoHeats() throws {
        #expect(try Champion.plan(finalists: [], laneCount: 4, seed: 1).isEmpty)
    }

    @Test(arguments: [1, 5, 0, -1])
    func unsupportedLaneCountsThrow(lanes: Int) {
        #expect(throws: PlanError.unsupportedLaneCount(lanes)) {
            try Champion.plan(finalists: finalists(3), laneCount: lanes, seed: 1)
        }
    }

    @Test func duplicateFinalistsThrow() {
        let dup = finalists(2) + finalists(1)
        #expect(throws: PlanError.duplicateEntryID(EntryID(1))) {
            try Champion.plan(finalists: dup, laneCount: 4, seed: 1)
        }
    }
}

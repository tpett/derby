import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)
private let hawks = LevelID(2)

private func entry(
    _ id: Int64, level: LevelID? = foxes, class cls: RacerClass = .official,
    checkedIn: Bool = true, withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: level, class: cls, bodyType: .wood, checkedIn: checkedIn,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
}

private func settings(lanes: Int = 4, drop: Bool = true, awards: Int = 3) -> Settings {
    var s = Settings()
    s.laneCount = lanes
    s.dropSlowest = drop
    s.awardsPerLevel = awards
    return s
}

/// One heat per car; each lane gets the matching time, `nil` is a DNF.
private func derbyRuns(_ id: Int64, _ times: [Int?]) -> [Run] {
    times.enumerated().map { i, t in
        Run(
            heatID: Int(id) * 10 + i, attempt: 1, lane: i + 1, entryID: EntryID(id),
            timeUs: t, outcome: t == nil ? .dnf : .finished, acceptedAt: 1)
    }
}

private func mainHeats(for ids: [Int64], lanes: Int = 4) -> [Heat] {
    ids.flatMap { id in
        (0..<lanes).map { Heat(id: Int(id) * 10 + $0, sequence: Int(id) * 10 + $0, status: .done) }
    }
}

private struct Field {
    var entries: [Entry] = []
    var runs: [Run] = []
    var heats: [Heat] = []

    mutating func add(_ e: Entry, _ times: [Int?]) {
        entries.append(e)
        runs += derbyRuns(e.id.rawValue, times)
        heats += mainHeats(for: [e.id.rawValue], lanes: 4)
    }
}

private func flat(_ us: Int) -> [Int?] { [us, us, us, us] }

private func standings(
    _ f: Field, group: RankingGroup = .level(foxes), rounds: [RunOffRound] = [],
    settings s: Settings = settings()
) -> Standings {
    Ranking.standings(
        group: group, entries: f.entries, runs: f.runs, heats: f.heats, runOffs: rounds,
        settings: s)
}

private func places(_ s: Standings) -> [Int64: Int] {
    Dictionary(uniqueKeysWithValues: s.rows.map { ($0.entry.rawValue, $0.place) })
}

@Test func lowestAverageRanksFirstWithinLevel() {
    var f = Field()
    f.add(entry(1), flat(3_200_000))
    f.add(entry(2), flat(3_000_000))
    f.add(entry(3), flat(3_100_000))
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [2, 3, 1])
    #expect(s.rows.map(\.place) == [1, 2, 3])
}

@Test func otherLevelsAreNotRankedInThisLevel() {
    var f = Field()
    f.add(entry(1), flat(3_200_000))
    f.add(entry(2, level: hawks), flat(3_000_000))
    #expect(standings(f).rows.map(\.entry.rawValue) == [1])
    #expect(standings(f, group: .level(hawks)).rows.map(\.entry.rawValue) == [2])
}

@Test func rowOrderDoesNotDependOnInputOrder() {
    var f = Field()
    f.add(entry(3), flat(3_000_000))
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2), flat(3_000_000))
    var g = Field()
    g.add(entry(1), flat(3_000_000))
    g.add(entry(2), flat(3_000_000))
    g.add(entry(3), flat(3_000_000))
    #expect(standings(f).rows == standings(g).rows)
    #expect(standings(f).rows.map(\.entry.rawValue) == [1, 2, 3])
}

@Test func tiedCarsShareAPlaceAndNextPlaceIsSkipped() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2), flat(3_100_000))
    f.add(entry(3), flat(3_100_000))
    f.add(entry(4), flat(3_200_000))
    let s = standings(f, settings: settings(awards: 1))
    #expect(s.rows.map(\.place) == [1, 2, 2, 4])
}

@Test func averagesEqualAtFourDecimalsTie() {
    var f = Field()
    f.add(entry(1), flat(3_000_040))
    f.add(entry(2), flat(3_000_049))
    #expect(standings(f, settings: settings(awards: 1)).rows.map(\.place) == [1, 1])
}

@Test func averagesDifferingAtFourDecimalsDoNotTie() {
    var f = Field()
    f.add(entry(1), flat(3_000_040))
    f.add(entry(2), flat(3_000_060))
    #expect(standings(f).rows.map(\.place) == [1, 2])
}

@Test func incompleteCarsComeAfterAllCompleteCars() {
    var f = Field()
    f.add(entry(1), [3_000_000, nil, nil, 3_000_000])
    f.add(entry(2), flat(9_000_000))
    #expect(standings(f).rows.map(\.entry.rawValue) == [2, 1])
}

@Test func incompleteCarsOrderByFinishedRunsThenAverage() {
    var f = Field()
    f.add(entry(1), [3_000_000, nil, nil, nil])
    f.add(entry(2), [9_000_000, 9_000_000, nil, nil])
    f.add(entry(3), [4_000_000, 4_000_000, nil, nil])
    f.add(entry(4), [1_000_000, 1_000_000, 1_000_000, 1_000_000])
    f.add(entry(5), [5_000_000, nil, nil, nil])
    #expect(standings(f).rows.map(\.entry.rawValue) == [4, 3, 2, 1, 5])
}

@Test func incompleteCarsWithEqualFinishedAndAverageShareAPlace() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2), [4_000_000, 4_000_000, nil, nil])
    f.add(entry(3), [4_000_000, 4_000_000, nil, nil])
    #expect(standings(f).rows.map(\.place) == [1, 2, 2])
}

@Test func carWithNoFinishedRunIsLastWithoutAnAverage() {
    var f = Field()
    f.add(entry(1), [nil, nil, nil, nil])
    f.add(entry(2), [5_000_000, nil, nil, nil])
    f.add(entry(3), flat(3_000_000))
    #expect(standings(f).rows.map(\.entry.rawValue) == [3, 2, 1])
}

@Test func withdrawnAndRemovedCarsAreNotRanked() {
    var f = Field()
    f.add(entry(1, withdrawn: true), flat(1_000_000))
    f.add(entry(2, removed: true), flat(1_000_000))
    f.add(entry(3), flat(3_000_000))
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [3])
    #expect(s.rows.map(\.place) == [1])
}

@Test func carWithoutRunsIsListedLastWhenCheckedIn() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.entries.append(entry(2))
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows[1].isProvisional)
    #expect(!s.rows[0].isProvisional)
}

@Test func officialCarNotCheckedInAndWithoutRunsIsListedLast() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.entries.append(entry(2, checkedIn: false))
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows[1].isProvisional)
}

@Test func provisionalCarsWithEqualAveragesSharePlaceRegardlessOfFinishedRuns() {
    var f = Field()
    f.add(entry(2), flat(3_000_000))
    f.add(entry(1), flat(3_000_000))
    f.runs.removeAll { $0.entryID == EntryID(1) && $0.lane > 2 }
    f.runs.removeAll { $0.entryID == EntryID(2) && $0.lane > 3 }
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows.map(\.place) == [1, 1])
}

@Test(arguments: [(3, true), (2, false)])
func threeWayTieIsFlaggedWhenItsFirstPlaceIsAnAward(awards: Int, flagged: Bool) {
    var f = Field()
    f.add(entry(1), flat(1_000_000))
    f.add(entry(2), flat(2_000_000))
    for id in 10...12 { f.add(entry(Int64(id)), flat(3_000_000)) }
    let s = standings(f, settings: settings(awards: awards))
    #expect(s.rows.map(\.place) == [1, 2, 3, 3, 3])
    #expect(s.awardTies.isEmpty == !flagged)
}

@Test func provisionalCarsRankByAverageSoFarAfterSettledCars() {
    var f = Field()
    f.add(entry(1), flat(9_000_000))
    f.add(entry(2), flat(3_000_000))
    f.runs.removeAll { $0.entryID == EntryID(2) && $0.lane == 4 }
    let s = standings(f)
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows[1].isProvisional)
}

@Test func openCarsAreRankedOnlyOnceEveryLaneHasACountingRun() {
    var f = Field()
    f.add(entry(1, level: nil, class: .open), flat(3_000_000))
    f.add(entry(2, level: nil, class: .open), flat(2_000_000))
    f.runs.removeAll { $0.entryID == EntryID(2) && $0.lane == 4 }
    let s = standings(f, group: .open)
    #expect(s.rows.map(\.entry.rawValue) == [1])
}

@Test func openGroupHoldsOnlyOpenCarsAndLevelGroupOnlyOfficial() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2, level: foxes, class: .open), flat(2_000_000))
    #expect(standings(f).rows.map(\.entry.rawValue) == [1])
    #expect(standings(f, group: .open).rows.map(\.entry.rawValue) == [2])
}

@Test func allLevelsViewRanksOfficialCarsTogetherButNeverFlagsTies() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2, level: hawks), flat(3_000_000))
    f.add(entry(3, level: nil, class: .open), flat(1_000_000))
    let s = standings(f, group: .allLevels)
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows.map(\.place) == [1, 1])
    #expect(s.awardTies.isEmpty)
}

@Test func runOffRunsNeverEnterTheAverage() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.runs.append(
        Run(
            heatID: 900, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 1_000_000,
            outcome: .finished, acceptedAt: 5))
    f.heats.append(Heat(id: 900, stage: .runoff, sequence: 900, counts: false, status: .done))
    #expect(standings(f).rows[0].score.state == .complete(Average(hundredMicros: 30_000)))
}

@Test func championRunsNeverEnterMainStandings() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.runs.append(
        Run(
            heatID: 901, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 1_000_000,
            outcome: .finished, acceptedAt: 5))
    f.heats.append(Heat(id: 901, stage: .champion, sequence: 901, counts: true, status: .done))
    #expect(standings(f).rows[0].score.state == .complete(Average(hundredMicros: 30_000)))
}

@Test func emptyAndSingleCarLevels() {
    #expect(standings(Field()).rows.isEmpty)
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    let s = standings(f)
    #expect(s.rows.map(\.place) == [1])
    #expect(s.awardTies.isEmpty)
}

@Test(arguments: [(1, true), (2, true), (3, true), (4, false)])
func tieAffectsAwardOnlyWhenItsPlaceIsAnAward(firstTiedPlace: Int, flagged: Bool) {
    var f = Field()
    for i in 1..<firstTiedPlace {
        f.add(entry(Int64(i)), flat(1_000_000 * i))
    }
    f.add(entry(10), flat(1_000_000 * firstTiedPlace))
    f.add(entry(11), flat(1_000_000 * firstTiedPlace))
    let s = standings(f, settings: settings(awards: 3))
    #expect(s.rows.last!.place == firstTiedPlace)
    #expect(s.awardTies.isEmpty == !flagged)
    if flagged {
        #expect(s.awardTies == [Tie(place: firstTiedPlace, entries: [EntryID(10), EntryID(11)])])
    }
}

@Test func tieIsNotFlaggedWhenAwardsPerLevelIsOneAndTieIsForSecond() {
    var f = Field()
    f.add(entry(1), flat(1_000_000))
    f.add(entry(2), flat(2_000_000))
    f.add(entry(3), flat(2_000_000))
    #expect(standings(f, settings: settings(awards: 1)).awardTies.isEmpty)
    #expect(!standings(f, settings: settings(awards: 2)).awardTies.isEmpty)
}

@Test func tiesAmongProvisionalCarsAreNotFlagged() {
    var f = Field()
    f.add(entry(1), flat(3_000_000))
    f.add(entry(2), flat(3_000_000))
    f.runs.removeAll { $0.lane == 4 }
    #expect(standings(f).awardTies.isEmpty)
}

@Test func twoCarsThatNeverFinishStayTiedAndAreFlagged() {
    var f = Field()
    f.add(entry(1), [nil, nil, nil, nil])
    f.add(entry(2), [nil, nil, nil, nil])
    let s = standings(f)
    #expect(s.rows.map(\.place) == [1, 1])
    #expect(s.awardTies.count == 1)
}

private func runOffHeat(_ id: Int, status: HeatStatus = .done) -> Heat {
    Heat(id: id, stage: .runoff, sequence: id, counts: false, status: status)
}

private func runOffRun(
    heat: Int, entry: Int64, lane: Int = 1, us: Int?, at: Int64? = 10, attempt: Int = 1
) -> Run {
    Run(
        heatID: heat, attempt: attempt, lane: lane, entryID: EntryID(entry), timeUs: us,
        outcome: us == nil ? .dnf : .finished, acceptedAt: at)
}

private func tiedField(_ n: Int, extra: Int = 0) -> Field {
    var f = Field()
    for i in 1...n { f.add(entry(Int64(i)), flat(3_000_000)) }
    if extra > 0 { for i in 1...extra { f.add(entry(Int64(100 + i)), flat(5_000_000)) } }
    return f
}

private func round(_ ids: [Int64], heats: [Int]) -> RunOffRound {
    RunOffRound(tied: Set(ids.map(EntryID.init)), heatIDs: Set(heats))
}

@Test func runOffFinishOrderSettlesTiedPlaces() {
    var f = tiedField(3, extra: 1)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, lane: 1, us: 3_300_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
        runOffRun(heat: 900, entry: 3, lane: 3, us: 3_200_000),
    ]
    let s = standings(f, rounds: [round([1, 2, 3], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [2, 3, 1, 101])
    #expect(s.rows.map(\.place) == [1, 2, 3, 4])
    #expect(s.rows.prefix(3).allSatisfy { $0.settledByRunOff })
    #expect(!s.rows[3].settledByRunOff)
    #expect(s.awardTies.isEmpty)
}

@Test func runOffPlacesStartAtTheTiedPlaceNotAtOne() {
    var f = Field()
    f.add(entry(1), flat(1_000_000))
    f.add(entry(2), flat(2_000_000))
    f.add(entry(3), flat(2_000_000))
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 2, us: 3_000_000),
        runOffRun(heat: 900, entry: 3, lane: 2, us: 2_900_000),
    ]
    let s = standings(f, rounds: [round([2, 3], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [1, 3, 2])
    #expect(s.rows.map(\.place) == [1, 2, 3])
}

@Test func unfinishedRunOffCarLosesToAnyFinisher() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: nil),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 59_000_000),
    ]
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [2, 1])
    #expect(s.rows.map(\.place) == [1, 2])
}

@Test(arguments: [LaneOutcome.dnf, .jumpedRail, .disabled])
func everyUnfinishedOutcomeLosesToAFinisher(outcome: LaneOutcome) {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        Run(
            heatID: 900, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 1, outcome: outcome,
            acceptedAt: 10),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 9_000_000),
    ]
    #expect(
        standings(f, rounds: [round([1, 2], heats: [900])]).rows.map(\.entry.rawValue) == [2, 1])
}

@Test func twoUnfinishedRunOffCarsStayTied() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: nil),
        runOffRun(heat: 900, entry: 2, lane: 2, us: nil),
    ]
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.place) == [1, 1])
    #expect(s.awardTies.count == 1)
}

@Test func tiedRunOffIsRacedAgain() {
    var f = tiedField(2)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_000_000),
    ]
    let first = round([1, 2], heats: [900])
    let tiedAgain = standings(f, rounds: [first])
    #expect(tiedAgain.rows.map(\.place) == [1, 1])
    #expect(tiedAgain.awardTies.count == 1)

    f.runs += [
        runOffRun(heat: 901, entry: 1, us: 3_100_000),
        runOffRun(heat: 901, entry: 2, lane: 2, us: 3_000_000),
    ]
    let s = standings(f, rounds: [first, round([1, 2], heats: [901])])
    #expect(s.rows.map(\.entry.rawValue) == [2, 1])
    #expect(s.rows.map(\.place) == [1, 2])
}

@Test func roundsWithEqualTimestampsOrderByHeatIdInAnyInputOrder() {
    var f = tiedField(2)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
        runOffRun(heat: 901, entry: 1, us: 3_100_000),
        runOffRun(heat: 901, entry: 2, lane: 2, us: 3_000_000),
    ]
    let a = round([1, 2], heats: [900])
    let b = round([1, 2], heats: [901])
    #expect(standings(f, rounds: [a, b]).rows.map(\.entry.rawValue) == [1, 2])
    #expect(standings(f, rounds: [b, a]).rows.map(\.entry.rawValue) == [1, 2])
}

@Test func earlierRoundForASubsetDoesNotSettleTheCarsLeftTiedByALaterRound() {
    var f = tiedField(3)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000, at: 10),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000, at: 10),
        runOffRun(heat: 901, entry: 1, lane: 1, us: 3_000_000, at: 20),
        runOffRun(heat: 901, entry: 2, lane: 2, us: 3_000_000, at: 20),
        runOffRun(heat: 901, entry: 3, lane: 3, us: 3_500_000, at: 20),
    ]
    let old = round([1, 2], heats: [900])
    let new = round([1, 2, 3], heats: [901])
    for rounds in [[old, new], [new, old]] {
        let s = standings(f, rounds: rounds)
        #expect(s.rows.map(\.place) == [1, 1, 3])
    }
}

@Test func partiallyTiedRunOffIsRacedAgainOnlyAmongTheStillTiedCars() {
    var f = tiedField(3)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, lane: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_000_000),
        runOffRun(heat: 900, entry: 3, lane: 3, us: 3_500_000),
    ]
    let first = round([1, 2, 3], heats: [900])
    var s = standings(f, rounds: [first])
    #expect(s.rows.map(\.entry.rawValue) == [1, 2, 3])
    #expect(s.rows.map(\.place) == [1, 1, 3])
    #expect(s.awardTies == [Tie(place: 1, entries: [EntryID(1), EntryID(2)])])

    f.runs += [
        runOffRun(heat: 901, entry: 1, lane: 1, us: 3_200_000),
        runOffRun(heat: 901, entry: 2, lane: 2, us: 3_100_000),
    ]
    s = standings(f, rounds: [first, round([1, 2], heats: [901])])
    #expect(s.rows.map(\.entry.rawValue) == [2, 1, 3])
    #expect(s.rows.map(\.place) == [1, 2, 3])
}

@Test func runOffOverSeveralHeatsOrdersByRunOffTime() {
    var f = tiedField(5)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, lane: 1, us: 3_400_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_300_000),
        runOffRun(heat: 900, entry: 3, lane: 3, us: 3_200_000),
        runOffRun(heat: 901, entry: 4, lane: 1, us: 3_250_000),
        runOffRun(heat: 901, entry: 5, lane: 2, us: 3_900_000),
    ]
    let s = standings(f, rounds: [round([1, 2, 3, 4, 5], heats: [900, 901])])
    #expect(s.rows.map(\.entry.rawValue) == [3, 4, 2, 1, 5])
    #expect(s.rows.map(\.place) == [1, 2, 3, 4, 5])
}

@Test func runOffWithAMissingCarResultIsNotAppliedYet() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs.append(runOffRun(heat: 900, entry: 1, us: 3_000_000))
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.place) == [1, 1])
    #expect(s.awardTies.count == 1)
}

@Test func pendingRunOffResultIsNotApplied() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000, at: nil),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000, at: nil),
    ]
    #expect(standings(f, rounds: [round([1, 2], heats: [900])]).rows.map(\.place) == [1, 1])
}

@Test func voidedRunOffHeatIsNotApplied() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900, status: .voided))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
    ]
    #expect(standings(f, rounds: [round([1, 2], heats: [900])]).rows.map(\.place) == [1, 1])
}

@Test func latestAcceptedRunOffRunPerCarWins() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000, at: 10),
        runOffRun(heat: 900, entry: 1, us: 4_000_000, at: 20),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_500_000, at: 10),
    ]
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [2, 1])
}

@Test func runOffIsStaleWhenADifferentSetOfCarsIsTied() {
    var f = tiedField(2)
    f.add(entry(3), flat(3_000_000))
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
    ]
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.place) == [1, 1, 1])
    #expect(s.rows.allSatisfy { !$0.settledByRunOff })
}

@Test func runOffIsStaleWhenACorrectionBreaksTheTie() {
    var f = tiedField(2)
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_100_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_000_000),
    ]
    for i in f.runs.indices where f.runs[i].entryID == EntryID(1) && f.runs[i].heatID < 900 {
        f.runs[i].timeUs = 2_900_000
    }
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
    #expect(s.rows.map(\.place) == [1, 2])
    #expect(s.rows.allSatisfy { !$0.settledByRunOff })
}

@Test func correctedEarlierRoundMakesALaterRoundStaleInAnyInputOrder() {
    var f = tiedField(2)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000, at: 10),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_000_000, at: 10),
        runOffRun(heat: 901, entry: 1, us: 3_000_000, at: 20),
        runOffRun(heat: 901, entry: 2, lane: 2, us: 3_100_000, at: 20),
    ]
    let first = round([1, 2], heats: [900])
    let second = round([1, 2], heats: [901])
    #expect(standings(f, rounds: [second, first]).rows.map(\.entry.rawValue) == [1, 2])

    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_200_000, at: 30, attempt: 2),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000, at: 30, attempt: 2),
    ]
    #expect(standings(f, rounds: [first, second]).rows.map(\.entry.rawValue) == [2, 1])
    #expect(standings(f, rounds: [second, first]).rows.map(\.entry.rawValue) == [2, 1])
}

@Test func runOffUsesOnlyRunsInItsOwnHeats() {
    var f = tiedField(2)
    f.heats += [runOffHeat(900), runOffHeat(901)]
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
        runOffRun(heat: 901, entry: 1, us: 9_000_000, at: 99),
    ]
    let s = standings(f, rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [1, 2])
}

@Test func runOffForATieOutsideAwardPlacesStillSettlesPlaces() {
    var f = Field()
    for i in 1...3 { f.add(entry(Int64(i)), flat(Int(i) * 1_000_000)) }
    f.add(entry(4), flat(9_000_000))
    f.add(entry(5), flat(9_000_000))
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 4, us: 3_100_000),
        runOffRun(heat: 900, entry: 5, lane: 2, us: 3_000_000),
    ]
    let s = standings(f, rounds: [round([4, 5], heats: [900])])
    #expect(s.rows.map(\.entry.rawValue) == [1, 2, 3, 5, 4])
    #expect(s.rows.map(\.place) == [1, 2, 3, 4, 5])
}

@Test func standingsOfOtherGroupsIgnoreForeignRounds() {
    var f = tiedField(2)
    f.add(entry(7, level: hawks), flat(3_000_000))
    f.heats.append(runOffHeat(900))
    f.runs += [
        runOffRun(heat: 900, entry: 1, us: 3_000_000),
        runOffRun(heat: 900, entry: 2, lane: 2, us: 3_100_000),
    ]
    let s = standings(f, group: .level(hawks), rounds: [round([1, 2], heats: [900])])
    #expect(s.rows.map(\.place) == [1])
}

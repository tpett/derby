import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)
private let hawks = LevelID(2)
private let levels = [
    Level(id: foxes, name: "Foxes", sortOrder: 0), Level(id: hawks, name: "Hawks", sortOrder: 1),
]

private func car(
    _ id: Int64, level: LevelID = foxes, withdrawn: Bool = false, class cls: RacerClass = .official
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: cls == .open ? nil : level, class: cls, bodyType: .wood, checkedIn: true,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil)
}

private func settings(lanes: Int = 2, drop: Bool = false) -> Settings {
    var s = Settings()
    s.laneCount = lanes
    s.dropSlowest = drop
    s.awardsPerLevel = 1
    return s
}

private struct Race {
    var entries: [Entry] = []
    var runs: [Run] = []
    var heats: [Heat] = []
    var rounds: [RunOffRound] = []
    var nextHeat = 1

    /// One heat per lane for the car, so each lane has its own counting run.
    mutating func run(
        _ id: Int64, stage: HeatStage, times: [Int?], level: LevelID = foxes, voided: Bool = false
    ) {
        if !entries.contains(where: { $0.id.rawValue == id }) { entries.append(car(id, level: level)) }
        for (index, time) in times.enumerated() {
            let heat = nextHeat
            nextHeat += 1
            heats.append(
                Heat(
                    id: heat, stage: stage, kind: .scheduled, sequence: heat,
                    counts: stage == .main || stage == .champion,
                    status: voided ? .voided : .done))
            runs.append(
                Run(
                    heatID: heat, attempt: 1, lane: index + 1, entryID: EntryID(id), timeUs: time,
                    outcome: time == nil ? .dnf : .finished, acceptedAt: 1))
        }
    }

    @discardableResult
    mutating func runOff(
        stage: HeatStage, times: [Int64: Int?], acceptedAt: Int64 = 50
    ) -> RunOffRound {
        let heat = nextHeat
        nextHeat += 1
        heats.append(Heat(id: heat, stage: stage, kind: .oneOff, sequence: heat, counts: false, status: .done))
        for (lane, id) in times.keys.sorted().enumerated() {
            let time = times[id]!
            runs.append(
                Run(
                    heatID: heat, attempt: 1, lane: lane + 1, entryID: EntryID(id), timeUs: time,
                    outcome: time == nil ? .dnf : .finished, acceptedAt: acceptedAt))
        }
        let round = RunOffRound(tied: Set(times.keys.map(EntryID.init)), heatIDs: [heat])
        rounds.append(round)
        return round
    }

    func standings(_ finalists: [Int64], _ s: Settings = settings()) -> Standings {
        Ranking.championStandings(
            finalists: Set(finalists.map(EntryID.init)), entries: entries, runs: runs, heats: heats,
            runOffs: rounds, settings: s)
    }

    func report(_ finalists: [Int64], _ s: Settings = settings()) -> RunOffReport {
        RunOffReport.make(
            levels: levels, entries: entries, runs: runs, heats: heats, rounds: rounds,
            champion: Set(finalists.map(EntryID.init)), settings: s)
    }
}

private func places(_ s: Standings) -> [[Int64]] {
    Dictionary(grouping: s.rows, by: \.place).sorted { $0.key < $1.key }
        .map { $0.value.map(\.entry.rawValue).sorted() }
}

@Suite struct ChampionStandingsTests {
    @Test func ranksFinalistsByChampionRunsAndIgnoresTheMainRace() {
        var race = Race()
        race.run(1, stage: .main, times: [2_000_000, 2_000_000])
        race.run(2, stage: .main, times: [3_000_000, 3_000_000])
        race.run(1, stage: .champion, times: [3_200_000, 3_200_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000])
        let standings = race.standings([1, 2])
        #expect(standings.group == .champion)
        #expect(standings.rows.map(\.entry.rawValue) == [2, 1])
        #expect(standings.rows.map(\.place) == [1, 2])
    }

    @Test func onlyTheFinalistsAreRanked() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000], level: hawks)
        race.run(3, stage: .main, times: [2_000_000, 2_000_000])
        #expect(race.standings([1, 2]).rows.map(\.entry.rawValue) == [1, 2])
    }

    @Test func aWithdrawnFinalistIsNotRanked() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000])
        race.entries[0] = car(1, withdrawn: true)
        #expect(race.standings([1, 2]).rows.map(\.entry.rawValue) == [2])
    }

    @Test func aFinalistCorrectedToOpenIsNotRankedAndNeverInARunOff() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        race.entries[0] = car(1, class: .open)
        let standings = race.standings([1, 2])
        #expect(standings.rows.map(\.entry.rawValue) == [2])
        #expect(race.report([1, 2]).ties.isEmpty)
    }

    @Test func aFinalistWithoutEveryLaneIsProvisionalAndRanksBehindCompleteCars() {
        var race = Race()
        race.run(1, stage: .champion, times: [2_000_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000])
        let standings = race.standings([1, 2])
        #expect(standings.rows.map(\.entry.rawValue) == [2, 1])
        #expect(standings.rows.map(\.isProvisional) == [false, true])
        #expect(standings.awardTies.isEmpty)
    }

    @Test func aFinalistListedWithNoRunsYetStillAppearsLast() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.entries.append(car(2))
        let standings = race.standings([1, 2])
        #expect(standings.rows.map(\.entry.rawValue) == [1, 2])
        #expect(standings.rows[1].isProvisional)
    }

    @Test func dropSlowestAppliesToTheChampionLanes() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 9_000_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000])
        #expect(race.standings([1, 2], settings(drop: true)).rows.map(\.entry.rawValue) == [1, 2])
        #expect(race.standings([1, 2], settings(drop: false)).rows.map(\.entry.rawValue) == [2, 1])
    }

    @Test func aTieInsideThePodiumIsAnAwardTieWhateverAwardsPerLevelSays() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_100_000, 3_100_000])
        race.run(3, stage: .champion, times: [3_100_000, 3_100_000])
        race.run(4, stage: .champion, times: [3_500_000, 3_500_000])
        race.run(5, stage: .champion, times: [3_600_000, 3_600_000])
        race.run(6, stage: .champion, times: [3_600_000, 3_600_000])
        let standings = race.standings([1, 2, 3, 4, 5, 6])
        #expect(standings.awardTies == [Tie(place: 2, entries: [EntryID(2), EntryID(3)])])
        #expect(places(standings) == [[1], [2, 3], [4], [5, 6]])
    }

    @Test func aChampionRunOffSplitsTheTieAndIsReportedAsMatched() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        let round = race.runOff(stage: .championRunoff, times: [1: 3_200_000, 2: 3_100_000])
        let standings = race.standings([1, 2])
        #expect(standings.rows.map(\.entry.rawValue) == [2, 1])
        #expect(standings.rows.map(\.place) == [1, 2])
        #expect(standings.rows.allSatisfy { $0.settledByRunOff })
        #expect(standings.awardTies.isEmpty && standings.matchedRunOffs == [round])
    }

    @Test func aMainStageRunOffForTheSameCarsDoesNotSettleTheChampionTie() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        race.runOff(stage: .runoff, times: [1: 3_200_000, 2: 3_100_000])
        let standings = race.standings([1, 2])
        #expect(standings.rows.map(\.place) == [1, 1])
        #expect(standings.matchedRunOffs.isEmpty)
    }

    @Test func aChampionRunOffThatTiesAgainNeedsAnotherAndALaterRoundDecides() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        race.runOff(stage: .championRunoff, times: [1: 3_100_000, 2: 3_100_000], acceptedAt: 50)
        #expect(race.standings([1, 2]).rows.map(\.place) == [1, 1])
        race.runOff(stage: .championRunoff, times: [1: 3_300_000, 2: 3_200_000], acceptedAt: 60)
        #expect(race.standings([1, 2]).rows.map(\.entry.rawValue) == [2, 1])
    }

    @Test func aLevelStandingIsUntouchedByChampionRunsAndRounds() {
        var race = Race()
        race.run(1, stage: .main, times: [3_000_000, 3_000_000])
        race.run(2, stage: .main, times: [3_100_000, 3_100_000])
        race.run(1, stage: .champion, times: [4_000_000, 4_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        let level = Ranking.standings(
            group: .level(foxes), entries: race.entries, runs: race.runs, heats: race.heats,
            settings: settings())
        #expect(level.rows.map(\.entry.rawValue) == [1, 2])
    }

    @Test func theReportListsAChampionTieAndItsOpenRunOffSeparatelyFromLevelTies() {
        var race = Race()
        race.run(1, stage: .main, times: [3_000_000, 3_000_000])
        race.run(2, stage: .main, times: [3_000_000, 3_000_000])
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        var report = race.report([1, 2])
        #expect(report.ties.map(\.group) == [.level(foxes), .champion])
        #expect(report.ties.map(\.entries) == [[EntryID(1), EntryID(2)], [EntryID(1), EntryID(2)]])

        let heat = race.nextHeat
        race.heats.append(
            Heat(id: heat, stage: .championRunoff, kind: .oneOff, sequence: heat, counts: false, status: .queued))
        let open = RunOffRound(tied: [EntryID(1), EntryID(2)], heatIDs: [heat])
        race.rounds = [open]
        report = race.report([1, 2])
        #expect(report.ties.map(\.openRound) == [nil, open])
        #expect(report.rounds.map(\.status) == [.awaitingResults])
    }

    @Test func aChampionRoundWithNoChampionRaceIsStale() {
        var race = Race()
        race.run(1, stage: .champion, times: [3_000_000, 3_000_000])
        race.run(2, stage: .champion, times: [3_000_000, 3_000_000])
        race.runOff(stage: .championRunoff, times: [1: 3_200_000, 2: 3_100_000])
        #expect(race.report([]).rounds.map(\.status) == [.stale])
        #expect(race.report([1, 2]).rounds.map(\.status) == [.settled])
    }

    @Test(arguments: 2...4, 0...14)
    func heatCountMatchesThePlan(lanes: Int, finalists: Int) throws {
        let plan = try Champion.plan(
            finalists: (0..<finalists).map { Finalist(entry: EntryID(Int64($0 + 1)), level: foxes, place: 1) },
            laneCount: lanes, seed: 1)
        #expect(Champion.heatCount(finalists: finalists, laneCount: lanes) == plan.count)
    }

    @Test func finalistChangeNamesCarsAddedAndRemoved() {
        let selection = FinalistSelection(
            finalists: [
                Finalist(entry: EntryID(1), level: foxes, place: 1),
                Finalist(entry: EntryID(3), level: hawks, place: 1),
            ], unsettled: [], levelsWithoutFinalists: [])
        #expect(Champion.finalistChange(entrants: [EntryID(1), EntryID(3)], selection: selection) == nil)
        let change = Champion.finalistChange(entrants: [EntryID(1), EntryID(2)], selection: selection)
        #expect(change == FinalistChange(added: [EntryID(3)], removed: [EntryID(2)]))
    }
}

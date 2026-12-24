import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)
private let hawks = LevelID(2)
private let levels = [
    Level(id: foxes, name: "Foxes", sortOrder: 0), Level(id: hawks, name: "Hawks", sortOrder: 1),
]

private func entry(
    _ id: Int64, level: LevelID? = foxes, class cls: RacerClass = .official, number: Int?? = nil,
    name: String? = nil, car: String? = nil, body: BodyType = .wood, withdrawn: Bool = false,
    removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: name ?? "Racer \(id)", carName: car ?? "Car \(id)",
        carNumber: number ?? Int(id), levelID: level, class: cls, bodyType: body,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
}

private func makeSettings(lanes: Int = 2, drop: Bool = false) -> Settings {
    var s = Settings()
    s.laneCount = lanes
    s.dropSlowest = drop
    return s
}

private func raced(_ id: Int64, _ times: [Int?]) -> (heats: [Heat], runs: [Run]) {
    let heats = times.indices.map {
        Heat(id: Int(id) * 10 + $0, sequence: Int(id) * 10 + $0, status: .done, hasAcceptedRuns: true)
    }
    let runs = times.enumerated().map { i, t in
        Run(
            heatID: Int(id) * 10 + i, attempt: 1, lane: i + 1, entryID: EntryID(id), timeUs: t,
            outcome: t == nil ? .dnf : .finished, acceptedAt: 100 + Int64(id))
    }
    return (heats, runs)
}

private struct RunOffHeat {
    var id: Int
    var cars: [Int64]
    var times: [Int?]
    var status: HeatStatus = .done
    /// The id of the first heat of the run-off round this heat belongs to; its own id when nil.
    var round: Int?
    var acceptedAt: Int64?
}

private struct Event {
    var entries: [Entry]
    var raceTimes: [Int64: [Int?]]
    var runOffs: [RunOffHeat] = []
    var settings = makeSettings()
    var title = "Spring 2027 Derby"

    func rows() -> [[String]] {
        let parts = raceTimes.sorted { $0.key < $1.key }.map { raced($0.key, $0.value) }
        let runOffHeats = runOffs.map {
            Heat(id: $0.id, stage: .runoff, sequence: $0.id, counts: false, status: $0.status)
        }
        let runOffRuns = runOffs.flatMap { heat in
            zip(heat.cars, heat.times).enumerated().map { lane, pair in
                Run(
                    heatID: heat.id, attempt: 1, lane: lane + 1, entryID: EntryID(pair.0),
                    timeUs: pair.1, outcome: pair.1 == nil ? .dnf : .finished,
                    acceptedAt: heat.acceptedAt ?? 5_000 + Int64(heat.id))
            }
        }
        let rounds = Dictionary(grouping: runOffs, by: { $0.round ?? $0.id }).values.map { heats in
            RunOffRound(
                tied: Set(heats.flatMap(\.cars).map(EntryID.init)), heatIDs: Set(heats.map(\.id)))
        }
        return ResultsCSV.rows(
            title: title, levels: levels, entries: entries,
            runs: parts.flatMap(\.runs) + runOffRuns, heats: parts.flatMap(\.heats) + runOffHeats,
            runOffs: rounds, settings: settings)
    }
}

struct ExportResultsCSVTests {
    private let header = [
        "Event", "Group", "Place", "Car number", "Car", "Racer", "Body type", "Average",
        "Best run", "Status",
    ]

    @Test func anEmptyEventHasOnlyTheHeader() {
        #expect(Event(entries: [], raceTimes: [:]).rows() == [header])
    }

    @Test func everyRowCarriesTheEventTitleAndTheDocumentParses() throws {
        let event = Event(
            entries: [entry(1), entry(2)], raceTimes: [1: [3_000_000, 3_100_000], 2: [4_000_000, 4_000_000]])
        let rows = event.rows()
        #expect(rows.count == 3)
        #expect(rows.dropFirst().allSatisfy { $0[0] == "Spring 2027 Derby" })
        #expect(rows.allSatisfy { $0.count == header.count })
        #expect(try CSVParser.parse(ResultsCSV.document(rows: rows)) == rows)
    }

    @Test func ranksByAverageWithFourDecimalSeconds() {
        let event = Event(
            entries: [entry(1, name: "Slow"), entry(2, name: "Fast")],
            raceTimes: [1: [4_000_000, 4_000_000], 2: [3_000_000, 3_100_000]])
        #expect(
            event.rows().dropFirst() == [
                ["Spring 2027 Derby", "Foxes", "1", "2", "Car 2", "Fast", "wood", "3.0500", "3.0000", "Complete"],
                ["Spring 2027 Derby", "Foxes", "2", "1", "Car 1", "Slow", "wood", "4.0000", "4.0000", "Complete"],
            ])
    }

    @Test func tiedCarsShareAPlace() {
        let event = Event(
            entries: [entry(1), entry(2), entry(3)],
            raceTimes: [1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000], 3: [5_000_000, 5_000_000]])
        #expect(event.rows().dropFirst().map { $0[2] } == ["1", "1", "3"])
    }

    @Test func levelsComeInSortOrderThenOpen() {
        let event = Event(
            entries: [
                entry(1, level: hawks), entry(2, level: nil, class: .open), entry(3, level: foxes),
            ],
            raceTimes: [1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000], 3: [3_000_000, 3_000_000]])
        #expect(event.rows().dropFirst().map { $0[1] } == ["Foxes", "Hawks", "Open"])
    }

    @Test func inputOrderDoesNotChangeTheOutput() {
        let entries = [entry(1), entry(2), entry(3), entry(4, level: hawks)]
        let times: [Int64: [Int?]] = [
            1: [3_000_000, 3_200_000], 2: [3_000_000, 3_200_000], 3: [2_900_000, 3_900_000],
            4: [3_300_000, 3_300_000],
        ]
        let forward = Event(entries: entries, raceTimes: times)
        let backward = Event(entries: entries.reversed(), raceTimes: times)
        let parts = times.sorted { $0.key < $1.key }.map { raced($0.key, $0.value) }
        let shuffled = ResultsCSV.rows(
            title: forward.title, levels: levels.reversed(), entries: entries.reversed(),
            runs: parts.flatMap(\.runs).reversed(), heats: parts.flatMap(\.heats).reversed(), runOffs: [],
            settings: forward.settings)
        #expect(forward.rows() == backward.rows())
        #expect(forward.rows() == shuffled)
    }

    @Test func withdrawnAndRemovedCarsAreLeftOut() {
        let event = Event(
            entries: [entry(1), entry(2, withdrawn: true), entry(3, removed: true)],
            raceTimes: [1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000], 3: [3_000_000, 3_000_000]])
        #expect(event.rows().dropFirst().map { $0[3] } == ["1"])
    }

    @Test func anUnnumberedCarHasABlankCarNumber() {
        let event = Event(
            entries: [entry(1, number: .some(nil))], raceTimes: [1: [3_000_000, 3_000_000]])
        #expect(event.rows()[1][3] == "")
    }

    @Test(arguments: 2...4)
    func aCarThatRanEveryLaneIsCompleteOnAnyLaneCount(lanes: Int) {
        var event = Event(entries: [entry(1)], raceTimes: [1: Array(repeating: 3_000_000, count: lanes)])
        event.settings = makeSettings(lanes: lanes)
        #expect(event.rows()[1][7...9] == ["3.0000", "3.0000", "Complete"])
    }

    @Test(arguments: 2...4)
    func aCarMissingALaneIsProvisionalWithNoAverageOfAnUnfinishedRun(lanes: Int) {
        var event = Event(
            entries: [entry(1)], raceTimes: [1: Array(repeating: 3_000_000, count: lanes - 1)])
        event.settings = makeSettings(lanes: lanes)
        #expect(event.rows()[1][7...9] == ["3.0000", "3.0000", "Provisional"])
    }

    @Test func tooManyUnfinishedRunsMakeACarIncompleteWithABlankAverage() {
        let event = Event(entries: [entry(1)], raceTimes: [1: [nil, nil]])
        #expect(event.rows()[1][7...9] == ["", "", "Incomplete"])
    }

    @Test func aCarWithNoRunsIsListedProvisionalWithBlanks() {
        let event = Event(entries: [entry(1)], raceTimes: [:])
        #expect(event.rows()[1][2...] == ["1", "1", "Car 1", "Racer 1", "wood", "", "", "Provisional"])
    }

    @Test func printedBodyTypeIsReported() {
        let event = Event(entries: [entry(1, body: .printed)], raceTimes: [:])
        #expect(event.rows()[1][6] == "printed")
    }

    @Test func theDropRuleAppliesToTheAverageButTheBestRunIsStillTheFastest() {
        var event = Event(
            entries: [entry(1)], raceTimes: [1: [3_000_000, 3_200_000, 9_000_000, 3_100_000]])
        event.settings = makeSettings(lanes: 4, drop: true)
        #expect(event.rows()[1][7...9] == ["3.1000", "3.0000", "Complete"])
    }

    @Test func timesRoundHalfUpToTheNearestHundredMicroseconds() {
        let event = Event(entries: [entry(1)], raceTimes: [1: [3_000_050, 3_000_050]])
        #expect(event.rows()[1][7] == "3.0001")
        let below = Event(entries: [entry(1)], raceTimes: [1: [3_000_049, 3_000_049]])
        #expect(below.rows()[1][7] == "3.0000")
    }

    @Test func subSecondTimesKeepTheirLeadingZeros() {
        let event = Event(entries: [entry(1)], raceTimes: [1: [50_000, 50_000]])
        #expect(event.rows()[1][7...8] == ["0.0500", "0.0500"])
    }

    @Test func hostileAndUnicodeTextSurvivesTheRoundTrip() throws {
        let event = Event(
            entries: [entry(1, name: "=HYPERLINK(\"x\")", car: "Ünï, \"Zoom\"\nCar 🏎")],
            raceTimes: [1: [3_000_000, 3_000_000]], title: "@Spring, \"Derby\" 日本語")
        let rows = event.rows()
        let parsed = try CSVParser.parse(ResultsCSV.document(rows: rows))
        #expect(parsed[1][0] == "'@Spring, \"Derby\" 日本語")
        #expect(parsed[1][4] == "Ünï, \"Zoom\"\nCar 🏎")
        #expect(parsed[1][5] == "'=HYPERLINK(\"x\")")
    }

    @Test func documentIsTheHeaderAndRowsAsCRLFRecords() {
        #expect(ResultsCSV.document(rows: [["a", "b"], ["c,d", "e"]]) == "a,b\r\n\"c,d\",e\r\n")
    }

    private func tiedPair(runOffs: [RunOffHeat], extra: [Entry] = [], extraTimes: [Int64: [Int?]] = [:])
        -> Event
    {
        Event(
            entries: [entry(1), entry(2)] + extra,
            raceTimes: [1: [3_000_000, 3_000_000], 2: [3_000_000, 3_000_000]].merging(extraTimes) { $1 },
            runOffs: runOffs)
    }

    private func places(_ event: Event) -> [[String]] {
        event.rows().dropFirst().map { [$0[2], $0[3]] }
    }

    @Test func aTieWithoutARunOffSharesAPlace() {
        #expect(places(tiedPair(runOffs: [])) == [["1", "1"], ["1", "2"]])
    }

    @Test func anAcceptedRunOffOrdersTheTiedCars() {
        let event = tiedPair(runOffs: [RunOffHeat(id: 900, cars: [1, 2], times: [3_200_000, 3_100_000])])
        #expect(places(event) == [["1", "2"], ["2", "1"]])
    }

    @Test func aRepeatedRunOffSettlesWhatTheFirstLeftTied() {
        let event = tiedPair(runOffs: [
            RunOffHeat(id: 900, cars: [1, 2], times: [3_100_000, 3_100_000]),
            RunOffHeat(id: 901, cars: [1, 2], times: [3_300_000, 3_200_000]),
        ])
        #expect(places(event) == [["1", "2"], ["2", "1"]])
    }

    @Test func aRerunOfARunOffHeatCountsAsTheRoundsLatestResult() {
        let event = tiedPair(runOffs: [
            RunOffHeat(id: 900, cars: [1, 2], times: [3_300_000, 3_200_000], acceptedAt: 5_000),
            RunOffHeat(id: 902, cars: [1], times: [3_100_000], round: 900, acceptedAt: 6_000),
        ])
        #expect(places(event) == [["1", "1"], ["2", "2"]])
    }

    @Test func aRunOffSplitOverSeveralHeatsOrdersByRunOffTime() {
        var event = tiedPair(
            runOffs: [
                RunOffHeat(id: 900, cars: [1, 2], times: [3_300_000, 3_200_000], round: 900),
                RunOffHeat(id: 901, cars: [3], times: [3_100_000], round: 900),
            ], extra: [entry(3)], extraTimes: [3: [3_000_000, 3_000_000]])
        event.settings = makeSettings(lanes: 2)
        #expect(places(event) == [["1", "3"], ["2", "2"], ["3", "1"]])
    }

    @Test func aRunOffIsIgnoredOnceADifferentSetOfCarsIsTied() {
        let event = tiedPair(
            runOffs: [RunOffHeat(id: 900, cars: [1, 2], times: [3_200_000, 3_100_000])],
            extra: [entry(3)], extraTimes: [3: [3_000_000, 3_000_000]])
        #expect(places(event) == [["1", "1"], ["1", "2"], ["1", "3"]])
    }

    @Test func aRunOffIsIgnoredOnceACorrectionBreaksTheTie() {
        let event = tiedPair(
            runOffs: [RunOffHeat(id: 900, cars: [1, 2], times: [3_300_000, 3_100_000])],
            extraTimes: [2: [3_400_000, 3_400_000]])
        #expect(places(event) == [["1", "1"], ["2", "2"]])
    }

    @Test func aVoidedOrUnracedRunOffChangesNothing() {
        let voided = tiedPair(runOffs: [
            RunOffHeat(id: 900, cars: [1, 2], times: [3_200_000, 3_100_000], status: .voided)
        ])
        #expect(places(voided) == [["1", "1"], ["1", "2"]])
    }

    @Test func aDNFInARunOffLosesToAFinisher() {
        let event = tiedPair(runOffs: [RunOffHeat(id: 900, cars: [1, 2], times: [nil, 3_100_000])])
        #expect(places(event) == [["1", "2"], ["2", "1"]])
    }

    @Test func runOffTimesNeverChangeTheAverageOrBestRun() {
        let event = tiedPair(runOffs: [RunOffHeat(id: 900, cars: [1, 2], times: [2_000_000, 1_000_000])])
        #expect(event.rows().dropFirst().allSatisfy { $0[7] == "3.0000" && $0[8] == "3.0000" })
    }
}

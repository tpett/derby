import DerbyCore
import XCTest

@testable import DerbyApp

final class StandingsModelTests: XCTestCase {
    private struct Race {
        var entries: [Entry]
        var runs: [Run] = []
        var heats: [Heat] = []
    }

    private let levelNames = [hawksLevel: "Hawks", foxesLevel: "Foxes"]

    /// One heat per run; `nil` is a DNF. Fewer times than `laneCount` leaves the car provisional.
    private func race(
        _ entries: [Entry], _ times: [Int64: [Int?]], stage: HeatStage = .main, counts: Bool = true,
        into race: Race? = nil
    ) -> Race {
        var result = race ?? Race(entries: entries)
        var heatID = result.heats.count
        for (id, lanes) in times.sorted(by: { $0.key < $1.key }) {
            for (index, time) in lanes.enumerated() {
                heatID += 1
                result.heats.append(
                    Heat(
                        id: heatID, stage: stage, sequence: heatID, counts: counts, status: .done,
                        hasAcceptedRuns: true))
                result.runs.append(
                    Run(
                        heatID: heatID, attempt: 1, lane: index + 1, entryID: EntryID(id), timeUs: time,
                        outcome: time == nil ? .dnf : .finished, acceptedAt: Int64(heatID)))
            }
        }
        return result
    }

    private func settings(drop: Bool = false) -> Settings {
        var settings = Settings()
        settings.laneCount = 2
        settings.dropSlowest = drop
        return settings
    }

    private func model(
        _ race: Race, group: DisplayGroup = .level(hawksLevel), topN: Int? = nil, page: Int = 0,
        heatsComplete: Int = 7, heatsTotal: Int = 24, drop: Bool = false, standings override: Standings? = nil
    ) -> StandingsModel {
        let ranking: RankingGroup =
            switch group {
            case .allLevels: .allLevels
            case .level(let id): .level(id)
            case .open: .open
            case .champion: .allLevels
            }
        let standings =
            override
            ?? Ranking.standings(
                group: ranking, entries: race.entries, runs: race.runs, heats: race.heats,
                settings: settings(drop: drop))
        return StandingsModel.make(
            StandingsInput(
                group: group, standings: standings, entries: race.entries, levelNames: levelNames,
                runs: race.runs, heats: race.heats, dropSlowest: drop, topN: topN,
                heatsComplete: heatsComplete, heatsTotal: heatsTotal, page: page))
    }

    /// The champion ranking comes from the caller; any complete standings over these cars stands in for it.
    private func finalists(_ cars: [Entry], _ times: [Int64: Int]) -> Standings {
        let stand = race(cars, times.mapValues { [$0, $0] })
        return Ranking.standings(
            group: .allLevels, entries: cars, runs: stand.runs, heats: stand.heats, settings: settings())
    }

    private let three = [car(1, name: "Rowan B.", number: 21), car(2, number: 12), car(3)]

    private var threeTimes: [Int64: [Int?]] {
        [1: [3_048_800, 3_048_800], 2: [3_056_100, 3_070_000], 3: [3_061_700, 3_061_700]]
    }

    func testRowsFollowRankWithCarRacerAverageAndBestRun() {
        let result = model(race(three, threeTimes))
        XCTAssertEqual(result.rows.map(\.placeText), ["1", "2", "3"])
        XCTAssertEqual(result.rows.map(\.entry.rawValue), [1, 3, 2])
        XCTAssertEqual(result.rows[0].carText, "#21")
        XCTAssertEqual(result.rows[0].racerName, "Rowan B.")
        XCTAssertEqual(result.rows[0].averageText, "3.0488")
        XCTAssertEqual(result.rows[0].bestRunText, "3.0488")
        XCTAssertEqual(result.rows[2].averageText, "3.0631")
        XCTAssertEqual(result.rows[2].bestRunText, "3.0561")
    }

    func testACarWithoutANumberShowsADash() {
        XCTAssertEqual(model(race(three, threeTimes)).rows[1].carText, "–")
    }

    func testTiesShowSharedPlaces() {
        let cars = [car(1), car(2), car(3), car(4)]
        let result = model(
            race(
                cars,
                [
                    1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000],
                    4: [3_300_000, 3_300_000],
                ]))
        XCTAssertEqual(result.rows.map(\.placeText), ["1", "2", "2", "4"])
    }

    func testBestRunIsTheFastestCountingRunNotTheDroppedAverageRun() {
        let result = model(race(three, threeTimes), drop: true)
        XCTAssertEqual(result.rows.first { $0.entry.rawValue == 2 }?.bestRunText, "3.0561")
    }

    func testIncompleteCarsShowIncompleteForTheAverage() {
        let result = model(race([car(1), car(2)], [1: [3_000_000, 3_000_000], 2: [3_100_000, nil]]))
        XCTAssertEqual(result.rows.map(\.averageText), ["3.0000", "Incomplete"])
        XCTAssertEqual(result.rows[1].bestRunText, "3.1000")
    }

    func testAnIncompleteCarWithNoFinishedRunShowsIncompleteAndADashForBest() {
        let result = model(race([car(1), car(2)], [1: [3_000_000, 3_000_000], 2: [nil, nil]]))
        XCTAssertEqual(result.rows[1].averageText, "Incomplete")
        XCTAssertEqual(result.rows[1].bestRunText, "–")
    }

    func testProvisionalCarsShowTheAverageSoFarAndAreMarked() {
        let result = model(race([car(1), car(2)], [1: [3_000_000, 3_000_000], 2: [3_200_000]]))
        XCTAssertEqual(result.rows.map(\.isProvisional), [false, true])
        XCTAssertEqual(result.rows[1].averageText, "3.2000")
        XCTAssertEqual(result.rows[1].bestRunText, "3.2000")
    }

    func testAProvisionalCarWithNoFinishedRunIsLastWithDashes() {
        let result = model(race([car(1), car(2)], [1: [3_000_000, 3_000_000]]))
        XCTAssertEqual(result.rows.map(\.entry.rawValue), [1, 2])
        XCTAssertEqual(result.rows[1].averageText, "–")
        XCTAssertEqual(result.rows[1].bestRunText, "–")
        XCTAssertTrue(result.rows[1].isProvisional)
    }

    func testRankColorsFollowPlacesOneToThreeInASingleLevel() {
        let cars = (1...5).map { car(Int64($0)) }
        var times: [Int64: [Int?]] = [:]
        for id in 1...5 { times[Int64(id)] = [3_000_000 + id * 10_000, 3_000_000 + id * 10_000] }
        let result = model(race(cars, times))
        XCTAssertEqual(result.rows.map(\.rankStyle), [.gold, .silver, .bronze, .plain, .plain])
    }

    func testTiedCarsShareTheRankColor() {
        let result = model(
            race(
                [car(1), car(2), car(3)],
                [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000]]))
        XCTAssertEqual(result.rows.map(\.rankStyle), [.gold, .silver, .silver])
    }

    func testAllLevelsUsesPlainNumbersAndNoWinnerBorder() {
        let cars = [car(1), car(2, level: foxesLevel), car(3)]
        let result = model(
            race(cars, [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_200_000, 3_200_000]]),
            group: .allLevels)
        XCTAssertEqual(result.rows.map(\.rankStyle), [.plain, .plain, .plain])
        XCTAssertEqual(result.rows.map(\.emphasized), [false, false, false])
    }

    func testOpenAndChampionViewsKeepRankColors() {
        let open = [car(1, racerClass: .open), car(2, racerClass: .open)]
        let openResult = model(
            race(open, [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]]), group: .open)
        XCTAssertEqual(openResult.rows.map(\.rankStyle), [.gold, .silver])

        let cars = [car(1), car(2, level: foxesLevel)]
        let base = race(cars, [:])
        let champion = race(
            cars, [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]], stage: .champion, into: base)
        let championResult = model(
            champion, group: .champion, standings: finalists(cars, [1: 3_000_000, 2: 3_100_000]))
        XCTAssertEqual(championResult.rows.map(\.rankStyle), [.gold, .silver])
        XCTAssertEqual(championResult.rows.map(\.emphasized), [true, false])
    }

    func testFirstPlaceIsEmphasizedInALevelView() {
        let result = model(race(three, threeTimes))
        XCTAssertEqual(result.rows.map(\.emphasized), [true, false, false])
    }

    func testProvisionalLeaderGetsNoRankColor() {
        let result = model(race([car(1)], [1: [3_000_000]]))
        XCTAssertEqual(result.rows[0].placeText, "1")
        XCTAssertEqual(result.rows[0].rankStyle, .plain)
        XCTAssertFalse(result.rows[0].emphasized)
    }

    func testLevelLabelShowsOnlyWhenSeveralLevelsAreShown() {
        let cars = [car(1), car(2, level: foxesLevel)]
        let times: [Int64: [Int?]] = [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]]
        let all = model(race(cars, times), group: .allLevels)
        XCTAssertEqual(all.rows.map(\.levelName), ["Hawks", "Foxes"])
        XCTAssertTrue(all.showsLevel)

        let single = model(race(cars, times), group: .level(hawksLevel))
        XCTAssertEqual(single.rows.map(\.levelName), [nil])
        XCTAssertFalse(single.showsLevel)

        let open = model(
            race([car(1, racerClass: .open)], [1: [3_000_000, 3_000_000]]), group: .open)
        XCTAssertEqual(open.rows.map(\.levelName), [nil])
        XCTAssertFalse(open.showsLevel)
    }

    func testChampionRaceShowsEachFinalistsLevel() {
        let cars = [car(1), car(2, level: foxesLevel)]
        let result = model(
            race(cars, [:]), group: .champion, standings: finalists(cars, [1: 3_000_000, 2: 3_100_000]))
        XCTAssertEqual(result.rows.map(\.levelName), ["Hawks", "Foxes"])
        XCTAssertTrue(result.showsLevel)
    }

    private func manyCars(_ count: Int) -> Race {
        let cars = (1...count).map { car(Int64($0)) }
        var times: [Int64: [Int?]] = [:]
        for id in 1...count { times[Int64(id)] = [3_000_000 + id * 1_000, 3_000_000 + id * 1_000] }
        return race(cars, times)
    }

    func testTenOrFewerCarsAreOnePage() {
        for count in [1, 9, 10] {
            let result = model(manyCars(count))
            XCTAssertEqual(result.pageCount, 1, "\(count) cars")
            XCTAssertEqual(result.rows.count, count)
        }
    }

    func testMoreThanTenCarsPageByTen() {
        let race = manyCars(25)
        XCTAssertEqual(model(race, page: 0).pageCount, 3)
        XCTAssertEqual(model(race, page: 0).rows.map(\.placeText), (1...10).map(String.init))
        XCTAssertEqual(model(race, page: 1).rows.map(\.placeText), (11...20).map(String.init))
        XCTAssertEqual(model(race, page: 2).rows.map(\.placeText), (21...25).map(String.init))
    }

    func testElevenCarsMakeASecondPageOfOne() {
        let race = manyCars(11)
        XCTAssertEqual(model(race, page: 1).rows.map(\.placeText), ["11"])
    }

    func testPageNumbersWrapAround() {
        let race = manyCars(25)
        XCTAssertEqual(model(race, page: 3).rows.first?.placeText, "1")
        XCTAssertEqual(model(race, page: 4).rows.first?.placeText, "11")
        XCTAssertEqual(model(race, page: -1).rows.first?.placeText, "21")
    }

    func testPageIsReported() {
        let result = model(manyCars(25), page: 1)
        XCTAssertEqual(result.page, 1)
        XCTAssertEqual(result.pageCount, 3)
    }

    func testTopNLimitsTheRowsAndThePages() {
        let race = manyCars(25)
        XCTAssertEqual(model(race, topN: 12).pageCount, 2)
        XCTAssertEqual(model(race, topN: 12, page: 1).rows.map(\.placeText), ["11", "12"])
        XCTAssertEqual(model(race, topN: 10).pageCount, 1)
        XCTAssertEqual(model(race, topN: 3).rows.map(\.placeText), ["1", "2", "3"])
        XCTAssertEqual(model(race, topN: 100).pageCount, 3)
        XCTAssertEqual(model(race, topN: nil).pageCount, 3)
    }

    func testTopNOfZeroShowsNoRows() {
        let result = model(manyCars(5), topN: 0)
        XCTAssertEqual(result.rows, [])
        XCTAssertEqual(result.pageCount, 1)
    }

    func testPageCountAgreesWithTheSequencer() {
        for rows in [0, 1, 10, 11, 20, 21, 35] {
            for topN in [nil, 5, 10, 15, 50] as [Int?] {
                let built = rows == 0 ? Race(entries: []) : manyCars(rows)
                let view = model(built, topN: topN)
                let places = Array(1...max(1, rows)).prefix(rows).map { $0 }
                XCTAssertEqual(
                    view.pageCount, DisplayPaging.pageCount(places: places, topN: topN),
                    "\(rows) rows, top \(String(describing: topN))")
            }
        }
    }

    private func tiedAtSecond() -> Race {
        race(
            (1...4).map { car(Int64($0)) },
            [
                1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000], 3: [3_100_000, 3_100_000],
                4: [3_300_000, 3_300_000],
            ])
    }

    func testTopNKeepsEveryCarTiedWithinTheFirstNPlaces() {
        let built = tiedAtSecond()
        XCTAssertEqual(model(built, topN: 2).rows.map(\.placeText), ["1", "2", "2"])
        XCTAssertEqual(model(built, topN: 1).rows.map(\.placeText), ["1"])
        XCTAssertEqual(model(built, topN: 3).rows.map(\.placeText), ["1", "2", "2"])
        XCTAssertEqual(model(built, topN: 4).rows.map(\.placeText), ["1", "2", "2", "4"])
    }

    func testTiesAtTheCutCanAddAPageThatTheRowCountWouldMiss() {
        let cars = (1...12).map { car(Int64($0)) }
        var times: [Int64: [Int?]] = [:]
        for id in 1...12 { times[Int64(id)] = [3_000_000, 3_000_000] }
        let built = race(cars, times)
        let view = model(built, topN: 1, page: 1)
        XCTAssertEqual(view.pageCount, 2)
        XCTAssertEqual(view.rows.count, 2)
    }

    func testEmptyStandingsHaveNoRowsOrFastestRun() {
        let result = model(Race(entries: []))
        XCTAssertEqual(result.rows, [])
        XCTAssertEqual(result.pageCount, 1)
        XCTAssertNil(result.panels.fastest)
        XCTAssertEqual(result.panels.fieldCount, 0)
    }

    func testFastestSingleRunNamesTheCar() {
        let result = model(race(three, threeTimes))
        XCTAssertEqual(result.panels.fastest?.timeText, "3.0488")
        XCTAssertEqual(result.panels.fastest?.racerName, "Rowan B.")
        XCTAssertEqual(result.panels.fastest?.caption, "Car 21")
    }

    func testFastestRunTieGoesToTheLowerEntry() {
        let cars = [car(2, name: "Two"), car(1, name: "One")]
        let result = model(race(cars, [1: [3_000_000, 3_100_000], 2: [3_000_000, 3_100_000]]))
        XCTAssertEqual(result.panels.fastest?.racerName, "One")
    }

    func testFastestRunCoversOnlyTheGroupShown() {
        let cars = [car(1), car(2, level: foxesLevel), car(3, racerClass: .open)]
        let built = race(
            cars, [1: [3_100_000, 3_100_000], 2: [3_000_000, 3_000_000], 3: [2_900_000, 2_900_000]])
        XCTAssertEqual(model(built, group: .level(hawksLevel)).panels.fastest?.timeText, "3.1000")
        XCTAssertEqual(model(built, group: .allLevels).panels.fastest?.timeText, "3.0000")
        XCTAssertEqual(model(built, group: .open).panels.fastest?.timeText, "2.9000")
    }

    func testFastestRunIgnoresRunOffsUncountedAndVoidedHeats() {
        let cars = [car(1), car(2)]
        var result = race(cars, [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]])
        result = race(cars, [1: [2_000_000]], stage: .runoff, into: result)
        result = race(cars, [1: [2_100_000]], counts: false, into: result)
        result.heats.append(Heat(id: 99, sequence: 99, status: .voided, hasAcceptedRuns: true))
        result.runs.append(
            Run(
                heatID: 99, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 1_000_000, outcome: .finished,
                acceptedAt: 99))
        XCTAssertEqual(model(result).panels.fastest?.timeText, "3.0000")
    }

    func testFastestRunUsesTheLatestAcceptedRunPerLane() {
        var result = race([car(1)], [1: [3_000_000, 3_000_000]])
        result.runs.append(
            Run(
                heatID: 1, attempt: 2, lane: 1, entryID: EntryID(1), timeUs: 3_500_000, outcome: .finished,
                acceptedAt: 50))
        XCTAssertEqual(model(result).panels.fastest?.timeText, "3.0000")
        XCTAssertEqual(model(result).rows[0].bestRunText, "3.0000")
    }

    func testChampionStandingsReadOnlyChampionRuns() {
        let cars = [car(1), car(2)]
        var result = race(cars, [1: [2_500_000, 2_500_000]])
        result = race(cars, [1: [3_000_000, 3_000_000], 2: [3_100_000, 3_100_000]], stage: .champion, into: result)
        let view = model(
            result, group: .champion, standings: finalists(cars, [1: 3_000_000, 2: 3_100_000]))
        XCTAssertEqual(view.panels.fastest?.timeText, "3.0000")
        XCTAssertEqual(view.rows[0].bestRunText, "3.0000")
    }

    func testHeatsCompleteAndFieldCountAreShown() {
        let result = model(race(three, threeTimes), heatsComplete: 7, heatsTotal: 24)
        XCTAssertEqual(result.panels.heatsComplete, 7)
        XCTAssertEqual(result.panels.heatsTotal, 24)
        XCTAssertEqual(result.panels.fieldCount, 3)
    }

    func testHeatsProgressIsAFractionOfTheTotal() {
        XCTAssertEqual(model(race(three, threeTimes), heatsComplete: 6, heatsTotal: 24).panels.progress, 25)
        XCTAssertEqual(model(race(three, threeTimes), heatsComplete: 0, heatsTotal: 0).panels.progress, 0)
        XCTAssertEqual(model(race(three, threeTimes), heatsComplete: 30, heatsTotal: 24).panels.progress, 100)
    }

    func testFieldCountsEveryRacerInTheGroupEvenBeyondTopN() {
        XCTAssertEqual(model(manyCars(25), topN: 3).panels.fieldCount, 25)
    }

    func testFieldExcludesWithdrawnRemovedAndOtherGroups() {
        var withdrawn = car(2)
        withdrawn.withdrawnAt = Date(timeIntervalSince1970: 1)
        var removed = car(3)
        removed.removedAt = Date(timeIntervalSince1970: 1)
        let entries = [car(1), withdrawn, removed, car(4, level: foxesLevel), car(5, racerClass: .open)]
        let result = race(entries, [1: [3_000_000, 3_000_000]])
        XCTAssertEqual(model(result, group: .level(hawksLevel)).panels.fieldCount, 1)
        XCTAssertEqual(model(result, group: .allLevels).panels.fieldCount, 2)
        XCTAssertEqual(model(result, group: .open).panels.fieldCount, 1)
    }

    func testOpenFieldIncludesCarsStillRacing() {
        let entries = [car(1, racerClass: .open), car(2, racerClass: .open)]
        let result = race(entries, [1: [3_000_000, 3_000_000], 2: [3_100_000]])
        let view = model(result, group: .open)
        XCTAssertEqual(view.rows.map(\.entry.rawValue), [1])
        XCTAssertEqual(view.panels.fieldCount, 2)
    }

    func testHeaderNamesTheGroupAndHowManyHeatsAreDone() {
        let cars = [car(1)]
        let result = race(cars, [1: [3_000_000, 3_000_000]])
        XCTAssertEqual(model(result, group: .allLevels, heatsComplete: 7).qualifier, "All levels · After heat 7")
        XCTAssertEqual(model(result, group: .level(hawksLevel), heatsComplete: 7).qualifier, "Hawks · After heat 7")
        XCTAssertEqual(model(result, group: .open, heatsComplete: 2).qualifier, "Open class · After heat 2")
        XCTAssertEqual(model(result, group: .champion, heatsComplete: 3).qualifier, "Champion race · After heat 3")
        XCTAssertEqual(model(result, group: .level(hawksLevel), heatsComplete: 0).qualifier, "Hawks")
    }

    func testNoteSaysWhetherTheSlowestRunIsDropped() {
        XCTAssertEqual(
            model(race(three, threeTimes), drop: true).panels.note,
            "Every car runs every lane. The slowest run is dropped.")
        XCTAssertEqual(model(race(three, threeTimes), drop: false).panels.note, "Every car runs every lane.")
    }

    func testAccessibilityLabelsSpeakPlaceCarAndTimes() {
        let cars = [car(1, name: "Rowan B.", number: 21), car(2), car(3)]
        let result = model(
            race(cars, [1: [3_000_000, 3_000_000], 2: [3_100_000, nil], 3: [3_200_000]]), group: .allLevels)
        XCTAssertEqual(
            result.rows[0].accessibilityLabel,
            "Place 1, Rowan B., car 21, Hawks, average 3.0000 seconds, best run 3.0000 seconds")
        XCTAssertEqual(
            result.rows[1].accessibilityLabel,
            "Place 2, Racer 2, Hawks, average incomplete, best run 3.1000 seconds")
        XCTAssertEqual(
            result.rows[2].accessibilityLabel,
            "Place 3, Racer 3, Hawks, average 3.2000 seconds so far, best run 3.2000 seconds")
    }
}

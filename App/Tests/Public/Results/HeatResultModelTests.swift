import DerbyCore
import XCTest

@testable import DerbyApp

final class HeatResultModelTests: XCTestCase {
    private func lane(
        _ lane: Int, _ timeUs: Int?, _ outcome: LaneOutcome = .finished, name: String? = nil
    ) -> HeatResultLane {
        HeatResultLane(
            lane: lane,
            car: PodiumCar(
                entry: EntryID(Int64(lane) * 10), racerName: name ?? "Racer \(lane)",
                carNumber: lane, carName: "Car \(lane)", averageText: nil),
            timeUs: timeUs, outcome: outcome)
    }

    private func model(_ lanes: [HeatResultLane], stage: HeatStage = .main, number: Int = 7) -> HeatResultModel {
        HeatResultModel.make(stage: stage, number: number, lanes: lanes)
    }

    func testRowsAreInFinishOrderWithPlacesAndGapsToFirst() {
        let result = model([
            lane(1, 3_054_400), lane(2, 3_100_200), lane(3, 3_041_200), lane(4, 3_067_100),
        ])
        XCTAssertEqual(result.rows.map(\.lane), [3, 1, 4, 2])
        XCTAssertEqual(result.rows.map(\.place), [1, 2, 3, 4])
        XCTAssertEqual(result.rows.map(\.timeText), ["3.0412", "3.0544", "3.0671", "3.1002"])
        XCTAssertEqual(
            result.rows.map(\.trailing), [.winner, .gap("+0.0132"), .gap("+0.0259"), .gap("+0.0590")])
    }

    func testOnlyFirstPlaceIsTheWinner() {
        let result = model([lane(1, 3_100_000), lane(2, 3_000_000)])
        XCTAssertEqual(result.rows.map(\.isWinner), [true, false])
    }

    func testTiesShareAPlaceAndTheNextPlaceIsSkipped() {
        let result = model([lane(1, 3_000_000), lane(2, 3_100_000), lane(3, 3_100_000), lane(4, 3_300_000)])
        XCTAssertEqual(result.rows.map(\.place), [1, 2, 2, 4])
        XCTAssertEqual(result.rows.map(\.lane), [1, 2, 3, 4])
    }

    func testTiedWinnersAreAllWinners() {
        let result = model([lane(1, 3_000_000), lane(2, 3_000_000), lane(3, 3_100_000)])
        XCTAssertEqual(result.rows.map(\.place), [1, 1, 3])
        XCTAssertEqual(result.rows.map(\.isWinner), [true, true, false])
    }

    func testPlacesMatchTheEngineEvenWhenTimesShowTheSameFourDecimals() {
        let lanes = [lane(1, 3_000_010), lane(2, 3_000_040)]
        let result = model(lanes)
        XCTAssertEqual(result.rows.map(\.place), [1, 2])
        XCTAssertEqual(result.rows.map(\.timeText), ["3.0000", "3.0000"])
        let engine = Scoring.places(
            in: lanes.map { LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: $0.outcome) })
        XCTAssertEqual(result.rows.map { engine[$0.lane] }, [1, 2])
    }

    func testPlacesAgreeWithTheEngineAcrossTiesAndUnfinishedCars() {
        let lanes = [lane(1, 3_000_000), lane(2, 3_000_000), lane(3, 3_000_001), lane(4, nil, .dnf)]
        let engine = Scoring.places(
            in: lanes.map { LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: $0.outcome) })
        for row in model(lanes).rows { XCTAssertEqual(row.place, engine[row.lane], "lane \(row.lane)") }
    }

    func testTimesThatShowDifferentFourDecimalsDoNotTie() {
        let result = model([lane(1, 3_000_049), lane(2, 3_000_051)])
        XCTAssertEqual(result.rows.map(\.place), [1, 2])
        XCTAssertEqual(result.rows[1].trailing, .gap("+0.0001"))
    }

    func testEveryUnfinishedOutcomeShowsDNFWithNoPlaceAndComesLast() {
        for outcome in [LaneOutcome.dnf, .jumpedRail, .disabled] {
            let result = model([lane(1, nil, outcome), lane(2, 3_100_000), lane(3, 3_000_000)])
            XCTAssertEqual(result.rows.map(\.lane), [3, 2, 1], "\(outcome)")
            let last = result.rows[2]
            XCTAssertNil(last.place, "\(outcome)")
            XCTAssertEqual(last.timeText, "DNF", "\(outcome)")
            XCTAssertEqual(last.trailing, .none, "\(outcome)")
            XCTAssertFalse(last.isWinner)
        }
    }

    func testUnfinishedCarsKeepLaneOrderAmongThemselves() {
        let result = model([lane(4, nil, .dnf), lane(2, nil, .jumpedRail), lane(3, 3_000_000)])
        XCTAssertEqual(result.rows.map(\.lane), [3, 2, 4])
    }

    func testAFinishedOutcomeWithoutATimeCountsAsUnfinished() {
        let result = model([lane(1, nil, .finished), lane(2, 3_000_000)])
        XCTAssertEqual(result.rows.map(\.lane), [2, 1])
        XCTAssertEqual(result.rows[1].timeText, "DNF")
        XCTAssertNil(result.rows[1].place)
    }

    func testNoFinisherMeansNoWinner() {
        let result = model([lane(1, nil, .dnf), lane(2, nil, .dnf)])
        XCTAssertEqual(result.rows.map(\.isWinner), [false, false])
        XCTAssertEqual(result.rows.map(\.place), [nil, nil])
    }

    func testLoneFinisherWins() {
        let result = model([lane(1, nil, .dnf), lane(2, 3_000_000), lane(3, nil, .dnf)])
        XCTAssertEqual(result.rows.first?.trailing, .winner)
        XCTAssertEqual(result.rows.first?.place, 1)
    }

    func testEveryLaneCountOrdersTheSame() {
        for count in 2...4 {
            let lanes = (1...count).map { lane($0, 3_000_000 + ($0 % 2 == 0 ? 0 : 100_000) + $0 * 1_000) }
            let result = model(lanes)
            let expected = lanes.sorted { $0.timeUs! < $1.timeUs! }.map(\.lane)
            XCTAssertEqual(result.rows.map(\.lane), expected, "\(count) lanes")
            XCTAssertEqual(result.rows.map(\.place), Array(1...count), "\(count) lanes")
        }
    }

    func testInputOrderDoesNotMatter() {
        let lanes = [lane(1, 3_050_000), lane(2, nil, .dnf), lane(3, 3_050_000), lane(4, 3_000_000)]
        let expected = model(lanes)
        XCTAssertEqual(model(lanes.reversed()), expected)
        XCTAssertEqual(model([lanes[2], lanes[0], lanes[3], lanes[1]]), expected)
    }

    func testNoLanesGivesNoRows() {
        XCTAssertEqual(model([]).rows, [])
    }

    func testACorrectionChangesTheOrderWhenTheModelIsRebuilt() {
        let before = model([lane(1, 3_000_000), lane(2, 3_100_000)])
        let after = model([lane(1, 3_200_000), lane(2, 3_100_000)])
        XCTAssertEqual(before.rows.map(\.lane), [1, 2])
        XCTAssertEqual(after.rows.map(\.lane), [2, 1])
        XCTAssertEqual(after.rows[0].trailing, .winner)
    }

    func testRowsCarryTheCarCaption() {
        XCTAssertEqual(model([lane(3, 3_000_000, name: "Rowan B.")]).rows[0].car.caption, "Car 3 · Car 3")
        XCTAssertEqual(model([lane(3, 3_000_000, name: "Rowan B.")]).rows[0].car.racerName, "Rowan B.")
    }

    func testHeadingNamesTheHeat() {
        XCTAssertEqual(model([], stage: .main, number: 7).title, "Heat 7 results")
        XCTAssertEqual(model([], stage: .runoff, number: 2).title, "Run-off results")
        XCTAssertEqual(model([], stage: .champion, number: 2).title, "Champion race · Heat 2 results")
        XCTAssertEqual(model([], stage: .championRunoff, number: 1).title, "Champion run-off results")
    }

    func testOrdinalSuffixes() {
        let expected: [Int: String] = [
            1: "ST", 2: "ND", 3: "RD", 4: "TH", 10: "TH", 11: "TH", 12: "TH", 13: "TH", 21: "ST", 22: "ND",
            23: "RD", 101: "ST", 111: "TH", 112: "TH",
        ]
        for (place, suffix) in expected {
            XCTAssertEqual(Ordinal.suffix(for: place), suffix, "\(place)")
        }
    }

    func testAccessibilityLabelsSpeakPlaceLaneRacerAndTime() {
        let result = model([lane(1, 3_054_400), lane(2, nil, .dnf), lane(3, 3_041_200, name: "Rowan B.")])
        XCTAssertEqual(result.rows[0].accessibilityLabel, "1st place, lane 3, Rowan B., 3.0412 seconds, winner")
        XCTAssertEqual(result.rows[1].accessibilityLabel, "2nd place, lane 1, Racer 1, 3.0544 seconds")
        XCTAssertEqual(result.rows[2].accessibilityLabel, "Lane 2, Racer 2, did not finish")
    }
}

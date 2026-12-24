import DerbyCore
import XCTest

@testable import DerbyApp

final class UpNextModelTests: XCTestCase {
    private let entries = (1...24).map { sceneEntry($0, racer: "Racer \($0)", car: "Car \($0)", number: Int($0) + 40) }

    private func lanes(_ first: Int64, count: Int = 4) -> [Int64?] {
        (0..<Int64(count)).map { first + $0 }
    }

    private func model(
        _ heats: [SceneHeat], laneCount: Int = 4, entries override: [Entry]? = nil, showPhotos: Bool = true,
        photos: [Int64] = []
    ) -> UpNextModel {
        UpNextModel.make(
            heats: heats, entries: override ?? entries, laneCount: laneCount, showPhotos: showPhotos,
            photos: InMemoryPhotoProvider(
                photos: Dictionary(uniqueKeysWithValues: photos.map { (EntryID($0), Data([1])) })))
    }

    private func queue(_ count: Int, firstSequence: Int = 8) -> [SceneHeat] {
        (0..<count).map { sceneHeat(firstSequence + $0, lanes: lanes(Int64($0 * 4 + 1))) }
    }

    func testNextHeatIsTheLowestQueuedSequence() {
        let heats = [
            sceneHeat(5, status: .done), sceneHeat(9, lanes: lanes(5)), sceneHeat(8, lanes: lanes(1)),
            sceneHeat(7, status: .staged),
        ]
        let m = model(heats)
        XCTAssertEqual(m.heatTitle, "Heat 3")
        XCTAssertEqual(m.cards.map(\.racerName), ["Racer 1", "Racer 2", "Racer 3", "Racer 4"])
    }

    func testOneCardPerLaneInLaneOrderForEveryLaneCount() {
        for laneCount in 2...4 {
            let heat = sceneHeat(1, lanes: Array(lanes(1, count: laneCount)))
            let m = model([heat], laneCount: laneCount)
            XCTAssertEqual(m.cards.map(\.lane), Array(1...laneCount))
            XCTAssertEqual(m.cards.map(\.entry), (1...laneCount).map { EntryID(Int64($0)) })
        }
    }

    func testCardShowsRacerCarAndCarNumber() {
        let card = model([sceneHeat(1)]).cards[0]
        XCTAssertEqual(card.racerName, "Racer 1")
        XCTAssertEqual(card.carName, "Car 1")
        XCTAssertEqual(card.carNumberText, "#41")
    }

    func testCardWithoutACarNumberHasNoNumberText() {
        var unnumbered = sceneEntry(1)
        unnumbered.carNumber = nil
        XCTAssertNil(model([sceneHeat(1, lanes: [1, nil, nil, nil])], entries: [unnumbered]).cards[0].carNumberText)
    }

    func testEmptyWithdrawnAndRemovedLanesKeepTheirCardsEmpty() {
        let roster = [sceneEntry(1), sceneEntry(2, withdrawn: true), sceneEntry(3, removed: true)]
        let m = model([sceneHeat(1, lanes: [1, 2, 3, nil])], entries: roster)
        XCTAssertEqual(m.cards.map(\.isEmpty), [false, true, true, true])
        XCTAssertEqual(m.cards.count, 4)
        XCTAssertFalse(m.cards[1].showsPhoto)
    }

    func testPhotosFollowSettingAndAvailability() {
        let heats = [sceneHeat(1)]
        XCTAssertEqual(model(heats, photos: [2, 4]).cards.map(\.showsPhoto), [false, true, false, true])
        XCTAssertEqual(
            model(heats, showPhotos: false, photos: [2, 4]).cards.map(\.showsPhoto), [false, false, false, false])
    }

    func testRightColumnListsTheFiveHeatsAfterTheNextHeat() {
        let m = model(queue(8))
        XCTAssertEqual(m.coming.count, 5)
        XCTAssertEqual(m.coming.map(\.title), (2...6).map { "Heat \($0)" })
        XCTAssertEqual(m.coming[0].carNumbers, ["#45", "#46", "#47", "#48"])
    }

    func testFewerThanFiveRemainingShowsWhatRemains() {
        XCTAssertEqual(model(queue(3)).coming.map(\.title), ["Heat 2", "Heat 3"])
        XCTAssertEqual(model(queue(1)).coming, [])
    }

    func testComingUpSkipsEmptyLanesAndCarsWithoutNumbers() {
        var unnumbered = sceneEntry(7)
        unnumbered.carNumber = nil
        let roster =
            entries.filter { ![EntryID(7), EntryID(8)].contains($0.id) } + [unnumbered, sceneEntry(8, withdrawn: true)]
        let heats = [sceneHeat(1), sceneHeat(2, lanes: [5, 6, 7, 8]), sceneHeat(3, lanes: [9, nil, nil, nil])]
        let m = model(heats, entries: roster)
        XCTAssertEqual(m.coming[0].carNumbers, ["#45", "#46"])
        XCTAssertEqual(m.coming[1].carNumbers, ["#49"])
    }

    func testNoQueuedHeatsLeavesNothingToShow() {
        let m = model([sceneHeat(1, status: .done), sceneHeat(2, status: .staged)])
        XCTAssertNil(m.heatTitle)
        XCTAssertEqual(m.cards, [])
        XCTAssertEqual(m.coming, [])
        XCTAssertEqual(UpNextModel.finishedText, "No more heats")
        XCTAssertEqual(model([]).cards, [])
    }

    func testInputOrderDoesNotChangeTheResult() {
        let heats = queue(7)
        XCTAssertEqual(model(heats), model(heats.reversed()))
    }

    func testRunOffAndChampionHeatsKeepTheirNames() {
        let heats = [sceneHeat(1, stage: .runoff), sceneHeat(2, stage: .champion, lanes: lanes(5))]
        XCTAssertEqual(model(heats).heatTitle, "Run-off")
        XCTAssertEqual(model(heats).coming.map(\.title), ["Champion race · Heat 1"])
    }
}

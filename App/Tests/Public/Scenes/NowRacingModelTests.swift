import DerbyCore
import XCTest

@testable import DerbyApp

final class NowRacingModelTests: XCTestCase {
    private let entries = (1...8).map { sceneEntry($0, racer: "Racer \($0)", car: "Car \($0)", number: Int($0) + 20) }

    private func model(
        _ heat: SceneHeat, heats: [SceneHeat]? = nil, entries override: [Entry]? = nil, laneCount: Int = 4,
        reverse: Bool = false, timerResult: Bool = false, showPhotos: Bool = true, photos: [Int64] = []
    ) -> NowRacingModel {
        NowRacingModel.make(
            heat: heat, heats: heats ?? [heat], entries: override ?? entries, levels: sceneLevels,
            laneCount: laneCount, reverseLaneOrder: reverse, hasTimerResult: timerResult,
            showPhotos: showPhotos,
            photos: InMemoryPhotoProvider(
                photos: Dictionary(uniqueKeysWithValues: photos.map { (EntryID($0), Data([1])) })))
    }

    func testOneRowPerLaneInLaneOrder() {
        let m = model(sceneHeat(1, status: .staged, lanes: [3, 1, 2, 4]))
        XCTAssertEqual(m.lanes.map(\.lane), [1, 2, 3, 4])
        XCTAssertEqual(m.lanes.map(\.entry), [3, 1, 2, 4].map { EntryID($0) })
    }

    func testRowShowsCarNumberRacerCarAndLevel() {
        let lane = model(sceneHeat(1, status: .staged)).lanes[0]
        XCTAssertEqual(lane.carNumber, "21")
        XCTAssertEqual(lane.racerName, "Racer 1")
        XCTAssertEqual(lane.carName, "Car 1")
        XCTAssertEqual(lane.levelName, "Hawks")
        XCTAssertEqual(lane.detail, "Car 1 · Hawks")
    }

    func testOpenClassCarReadsOpen() {
        let open = sceneEntry(9, open: true)
        let lane = model(sceneHeat(1, status: .staged, lanes: [9, 1, 2, 3]), entries: entries + [open]).lanes[0]
        XCTAssertEqual(lane.levelName, "Open")
        XCTAssertEqual(lane.detail, "Car 9 name · Open")
    }

    func testNilCarNumberHasNoNumberText() {
        var unnumbered = sceneEntry(9)
        unnumbered.carNumber = nil
        let lane = model(sceneHeat(1, status: .staged, lanes: [9, 1, 2, 3]), entries: entries + [unnumbered]).lanes[0]
        XCTAssertNil(lane.carNumber)
        XCTAssertEqual(lane.racerName, "Racer 9")
    }

    func testReverseLaneOrderListsHighestLaneFirstKeepingLaneNumbers() {
        let m = model(sceneHeat(1, status: .staged), reverse: true)
        XCTAssertEqual(m.lanes.map(\.lane), [4, 3, 2, 1])
        XCTAssertEqual(m.lanes.map(\.entry), [4, 3, 2, 1].map { EntryID($0) })
    }

    func testRowCountFollowsLaneCount() {
        for laneCount in 2...4 {
            let heat = sceneHeat(1, status: .staged, lanes: Array([1, 2, 3, 4].prefix(laneCount)).map { Int64?($0) })
            XCTAssertEqual(model(heat, laneCount: laneCount).lanes.count, laneCount)
            XCTAssertEqual(
                model(heat, laneCount: laneCount, reverse: true).lanes.map(\.lane), Array((1...laneCount).reversed()))
        }
    }

    func testUnplacedWithdrawnRemovedAndUnknownLanesAreEmptyButKeepTheirRows() {
        let roster = [
            sceneEntry(1), sceneEntry(2, withdrawn: true), sceneEntry(3, removed: true),
        ]
        let m = model(sceneHeat(1, status: .staged, lanes: [1, 2, 3, nil]), entries: roster)
        XCTAssertEqual(m.lanes.map(\.isEmpty), [false, true, true, true])
        XCTAssertEqual(m.lanes.map(\.lane), [1, 2, 3, 4])
        XCTAssertEqual(m.lanes[1].emptyText, "Empty lane")
        XCTAssertNil(m.lanes[1].racerName)
        XCTAssertNil(m.lanes[1].chip)
        XCTAssertFalse(m.lanes[1].showsPhoto)
        let unknown = model(sceneHeat(1, status: .staged, lanes: [77, nil, nil, nil]), entries: roster)
        XCTAssertTrue(unknown.lanes[0].isEmpty)
    }

    func testChipFollowsHeatStatus() {
        XCTAssertEqual(model(sceneHeat(1, status: .staged)).lanes[0].chip, .staged)
        XCTAssertEqual(model(sceneHeat(1, status: .armed)).lanes[0].chip, .ready)
        XCTAssertEqual(model(sceneHeat(1, status: .running)).lanes[0].chip, .racing)
        XCTAssertEqual(NowRacingModel.Chip.staged.label, "STAGED")
        XCTAssertEqual(NowRacingModel.Chip.ready.label, "READY")
        XCTAssertEqual(NowRacingModel.Chip.racing.label, "RACING")
        XCTAssertEqual(NowRacingModel.Chip.finished.label, "FINISHED")
    }

    func testArmedHeatStaysReadyWhenNoGateIsReported() {
        XCTAssertEqual(model(sceneHeat(1, status: .armed)).lanes.map(\.chip), Array(repeating: .ready, count: 4))
    }

    func testTimerResultShowsFinishedUntilAccepted() {
        for status in [HeatStatus.staged, .armed, .running] {
            XCTAssertEqual(model(sceneHeat(1, status: status), timerResult: true).lanes[0].chip, .finished)
        }
        XCTAssertNil(model(sceneHeat(1, status: .done), timerResult: true).lanes[0].chip)
    }

    func testIdleHeatsHaveNoChip() {
        for status in [HeatStatus.queued, .done, .voided] {
            XCTAssertNil(model(sceneHeat(1, status: status)).lanes[0].chip)
        }
    }

    func testPhotosFollowSettingAndAvailability() {
        let heat = sceneHeat(1, status: .staged)
        XCTAssertEqual(model(heat, photos: [1, 3]).lanes.map(\.showsPhoto), [true, false, true, false])
        XCTAssertEqual(
            model(heat, showPhotos: false, photos: [1, 3]).lanes.map(\.showsPhoto), Array(repeating: false, count: 4))
    }

    func testHeadlineCountsHeatsInTheStage() {
        let heats = (1...24).map { sceneHeat($0, status: $0 == 7 ? .staged : .queued) }
        XCTAssertEqual(model(heats[6], heats: heats).heatName.text, "Heat 7 of 24")
    }

    func testBottomStripNamesTheNextQueuedHeatsRacers() {
        let heats = [
            sceneHeat(1, status: .staged, lanes: [1, 2, 3, 4]), sceneHeat(3, lanes: [5, nil, 7, 8]),
            sceneHeat(2, lanes: [8, 7, 6, 5]),
        ]
        let m = model(heats[0], heats: heats)
        XCTAssertEqual(
            m.upcoming,
            .heat(
                name: "Heat 2",
                racers: [("Racer 8", "28"), ("Racer 7", "27"), ("Racer 6", "26"), ("Racer 5", "25")].map {
                    NowRacingModel.Racer(name: $0.0, carNumber: $0.1)
                }))
    }

    func testBottomStripSkipsEmptyLanesAndInactiveCars() {
        let roster = entries + [sceneEntry(9, withdrawn: true)]
        let heats = [sceneHeat(1, status: .staged), sceneHeat(2, lanes: [9, 2, nil, 4])]
        XCTAssertEqual(
            model(heats[0], heats: heats, entries: roster).upcoming,
            .heat(
                name: "Heat 2",
                racers: [
                    NowRacingModel.Racer(name: "Racer 2", carNumber: "22"), .init(name: "Racer 4", carNumber: "24"),
                ]))
    }

    func testAfterTheLastHeatTheStripReadsLastHeat() {
        let heats = [sceneHeat(1, status: .done), sceneHeat(2, status: .staged), sceneHeat(3, status: .voided)]
        XCTAssertEqual(model(heats[1], heats: heats).upcoming, .lastHeat)
        XCTAssertEqual(NowRacingModel.lastHeatText, "Last heat")
    }
}

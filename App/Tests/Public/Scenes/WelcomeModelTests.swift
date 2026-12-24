import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class WelcomeModelTests: XCTestCase {
    private let entries = [
        sceneEntry(1), sceneEntry(2), sceneEntry(3, withdrawn: true), sceneEntry(4, removed: true), sceneEntry(5),
    ]

    private func model(
        times: WelcomeTimes = WelcomeTimes(), troop: String? = "Troop TX-2456", showPhotos: Bool = true,
        photos: [Int64] = []
    ) -> WelcomeModel {
        WelcomeModel.make(
            title: "Worthy Derby", troopLine: troop, times: times, entries: entries, showPhotos: showPhotos,
            photos: InMemoryPhotoProvider(
                photos: Dictionary(uniqueKeysWithValues: photos.map { (EntryID($0), Data([1])) })))
    }

    func testThreeTimesShowInOrder() {
        let m = model(times: WelcomeTimes(checkin: "8:30 AM", racing: "10:00 AM", awards: "2:00 PM"))
        XCTAssertEqual(m.rows.map(\.label), ["Check-in & inspection", "Racing begins", "Awards"])
        XCTAssertEqual(m.rows.map(\.time), ["8:30 AM", "10:00 AM", "2:00 PM"])
    }

    func testAnEmptyTimeHidesItsRow() {
        let m = model(times: WelcomeTimes(checkin: nil, racing: "10:00 AM", awards: nil))
        XCTAssertEqual(m.rows.map(\.label), ["Racing begins"])
    }

    func testBlankAndWhitespaceTimesHideTheirRow() {
        let m = model(times: WelcomeTimes(checkin: "", racing: "   \n", awards: " after lunch "))
        XCTAssertEqual(m.rows.map(\.time), ["after lunch"])
    }

    func testNoTimesShowNoRows() {
        XCTAssertEqual(model().rows, [])
    }

    func testTroopLineReadsPresents() {
        XCTAssertEqual(model().troopLine, "Troop TX-2456 presents")
        XCTAssertNil(model(troop: nil).troopLine)
        XCTAssertNil(model(troop: "  ").troopLine)
    }

    func testSlideshowUsesActiveCarsWithAPhoto() {
        XCTAssertEqual(model(photos: [1, 3, 4, 5, 9]).slides, [EntryID(1), EntryID(5)])
    }

    func testPanelShowsOnlyWhenThereIsAPhoto() {
        XCTAssertTrue(model(photos: [2]).showsSlideshow)
        XCTAssertFalse(model().showsSlideshow)
        XCTAssertFalse(model(photos: [3, 4]).showsSlideshow)
    }

    func testPhotosOffHidesThePanelAndCentersTheText() {
        let m = model(showPhotos: false, photos: [1, 2])
        XCTAssertFalse(m.showsSlideshow)
        XCTAssertEqual(m.slides, [])
        XCTAssertTrue(m.centersText)
        XCTAssertFalse(model(photos: [1]).centersText)
    }

    func testCaptionNamesRacerAndCar() {
        let caption = WelcomeModel.caption(for: sceneEntry(1, racer: "Dexter F.", car: "Night Owl"))
        XCTAssertEqual(caption.racer, "Dexter F.")
        XCTAssertEqual(caption.car, "Night Owl")
    }
}

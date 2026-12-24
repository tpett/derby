import XCTest

@testable import DerbyApp

final class HeatNamingTests: XCTestCase {
    private let main = (1...24).map { sceneHeat($0) }

    func testMainHeatCountsScheduledHeatsInItsStage() {
        let name = HeatNaming.name(of: main[6], in: main)
        XCTAssertEqual(name.title, "Heat 7")
        XCTAssertEqual(name.total, "of 24")
        XCTAssertEqual(name.text, "Heat 7 of 24")
    }

    func testNumberFollowsSequenceNotInputOrder() {
        let name = HeatNaming.name(of: main[2], in: main.reversed())
        XCTAssertEqual(name.text, "Heat 3 of 24")
    }

    func testNumberIgnoresOtherStagesAndOneOffHeats() {
        let heats =
            [
                sceneHeat(1, sequence: 1, stage: .champion), sceneHeat(2, sequence: 2),
                sceneHeat(3, sequence: 3, kind: .oneOff), sceneHeat(4, sequence: 4),
                sceneHeat(5, sequence: 5, stage: .runoff),
            ]
        XCTAssertEqual(HeatNaming.name(of: heats[3], in: heats).text, "Heat 2 of 2")
    }

    func testVoidedHeatsAreNotCounted() {
        let heats = [sceneHeat(1, status: .voided), sceneHeat(2), sceneHeat(3)]
        XCTAssertEqual(HeatNaming.name(of: heats[2], in: heats).text, "Heat 2 of 2")
    }

    func testRunOffReadsRunOffWithoutNumbers() {
        let heats = [sceneHeat(1), sceneHeat(2, stage: .runoff)]
        let name = HeatNaming.name(of: heats[1], in: heats)
        XCTAssertEqual(name.text, "Run-off")
        XCTAssertNil(name.total)
    }

    func testChampionRunOffReadsRunOff() {
        let heats = [sceneHeat(1, stage: .championRunoff)]
        XCTAssertEqual(HeatNaming.name(of: heats[0], in: heats).text, "Run-off")
    }

    func testChampionHeatsReadChampionRace() {
        let heats = (1...5).map { sceneHeat($0, stage: .champion) }
        XCTAssertEqual(HeatNaming.name(of: heats[1], in: heats).text, "Champion race · Heat 2 of 5")
        XCTAssertEqual(HeatNaming.name(of: heats[1], in: heats).title, "Champion race · Heat 2")
    }

    func testOneOffHeatHasNoNumber() {
        let heats = [sceneHeat(1), sceneHeat(2, kind: .oneOff)]
        XCTAssertEqual(HeatNaming.name(of: heats[1], in: heats).text, "Extra heat")
    }

    func testHeatMissingFromTheListStillGetsANumber() {
        XCTAssertEqual(HeatNaming.name(of: sceneHeat(9, sequence: 9), in: []).text, "Heat 1 of 1")
    }
}

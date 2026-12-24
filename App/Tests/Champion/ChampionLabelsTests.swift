import XCTest

@testable import DerbyApp

final class ChampionLabelsTests: XCTestCase {
    func testHeatLabelNamesTheHeatAndTheRaceLength() {
        XCTAssertEqual(ChampionLabels.heat(2, of: 5), "Champion race · Heat 2 of 5")
    }

    func testChampionsLabelHeadsTheChampionPodium() {
        XCTAssertEqual(ChampionLabels.champions, "Champion race · Champions")
    }

    func testLevelPodiumHeadingNamesTheLevel() {
        XCTAssertEqual(ChampionLabels.champions(of: "Hawks"), "Hawks · Champions")
    }

    func testPublicHeatNamingUsesTheSharedHeatLabel() {
        let heats = (1...5).map { sceneHeat($0, stage: .champion) }
        XCTAssertEqual(
            HeatNaming.name(of: heats[1], in: heats).text, ChampionLabels.heat(2, of: 5))
    }
}

import DerbyCore
import XCTest

@testable import DerbyApp

final class PodiumHeadingTests: XCTestCase {
    private let names = [LevelID(2): "Hawks"]

    func testChampionRacePodiumReadsChampionRaceChampions() {
        let heading = PodiumHeading.resolve(group: .champion, levelNames: names)
        XCTAssertEqual(heading.text, "Champion race · Champions")
        XCTAssertEqual(heading.qualifier, "Champion race")
    }

    func testLevelPodiumNamesTheLevel() {
        let heading = PodiumHeading.resolve(group: .level(LevelID(2)), levelNames: names)
        XCTAssertEqual(heading.text, "Hawks · Champions")
        XCTAssertEqual(heading.qualifier, "Hawks")
    }

    func testOpenClassPodium() {
        XCTAssertEqual(
            PodiumHeading.resolve(group: .open, levelNames: names).text, "Open class · Champions")
    }
}

import DerbyCore
import XCTest

@testable import DerbyApp

final class RosterTilesTests: XCTestCase {
    func testAnEmptyRosterCountsZeroEverywhere() {
        let tiles = RosterTiles(roster: [], weightLimit: rosterLimit)
        XCTAssertEqual(tiles, RosterTiles(registered: 0, checkedIn: 0, passedWeighIn: 0, stillToArrive: 0))
    }

    func testCountsRegisteredCheckedInPassedAndStillToArrive() {
        let roster = [
            rosterEntry(1, number: 1, checkedIn: true, weight: 496, inspection: .passed),
            rosterEntry(2, number: 2, checkedIn: true, weight: 504),
            rosterEntry(3, number: 3, checkedIn: true),
            rosterEntry(4, number: 4),
        ]
        let tiles = RosterTiles(roster: roster, weightLimit: rosterLimit)
        XCTAssertEqual(tiles.registered, 4)
        XCTAssertEqual(tiles.checkedIn, 3)
        XCTAssertEqual(tiles.passedWeighIn, 1)
        XCTAssertEqual(tiles.stillToArrive, 1)
    }

    func testWithdrawnCarsAreNotCountedInAnyTile() {
        let roster = [
            rosterEntry(1, number: 1, checkedIn: true, weight: 490),
            rosterEntry(2, number: 2, checkedIn: true, weight: 490, withdrawn: true),
            rosterEntry(3, number: 3, withdrawn: true),
        ]
        let tiles = RosterTiles(roster: roster, weightLimit: rosterLimit)
        XCTAssertEqual(tiles, RosterTiles(registered: 1, checkedIn: 1, passedWeighIn: 1, stillToArrive: 0))
    }

    func testRemovedCarsAreNotCounted() {
        let roster = [rosterEntry(1, number: 1, checkedIn: true, weight: 490, removed: true)]
        XCTAssertEqual(
            RosterTiles(roster: roster, weightLimit: rosterLimit),
            RosterTiles(registered: 0, checkedIn: 0, passedWeighIn: 0, stillToArrive: 0))
    }

    func testAWeightExactlyAtTheLimitPassesAndOneHundredthOverDoesNot() {
        let roster = [
            rosterEntry(1, number: 1, checkedIn: true, weight: 500),
            rosterEntry(2, number: 2, checkedIn: true, weight: 501),
        ]
        XCTAssertEqual(RosterTiles(roster: roster, weightLimit: rosterLimit).passedWeighIn, 1)
    }

    func testTheLimitComesFromTheSettingNotAConstant() {
        let roster = [rosterEntry(1, number: 1, checkedIn: true, weight: 501)]
        XCTAssertEqual(RosterTiles(roster: roster, weightLimit: Weight(hundredths: 525)).passedWeighIn, 1)
    }

    func testUnnumberedCarsAreCountedLikeAnyOther() {
        let roster = [rosterEntry(1, number: nil), rosterEntry(2, number: nil, checkedIn: true)]
        let tiles = RosterTiles(roster: roster, weightLimit: rosterLimit)
        XCTAssertEqual(tiles.registered, 2)
        XCTAssertEqual(tiles.stillToArrive, 1)
    }

    func testCheckedInPlusStillToArriveAlwaysEqualsRegistered() {
        let roster = [
            rosterEntry(1, checkedIn: true), rosterEntry(2), rosterEntry(3, withdrawn: true),
            rosterEntry(4, checkedIn: true, removed: true), rosterEntry(5),
        ]
        let tiles = RosterTiles(roster: roster, weightLimit: rosterLimit)
        XCTAssertEqual(tiles.checkedIn + tiles.stillToArrive, tiles.registered)
    }

    func testInputOrderDoesNotMatter() {
        let roster = [
            rosterEntry(1, checkedIn: true, weight: 480), rosterEntry(2),
            rosterEntry(3, checkedIn: true, weight: 600),
        ]
        XCTAssertEqual(
            RosterTiles(roster: roster, weightLimit: rosterLimit),
            RosterTiles(roster: roster.reversed(), weightLimit: rosterLimit))
    }
}

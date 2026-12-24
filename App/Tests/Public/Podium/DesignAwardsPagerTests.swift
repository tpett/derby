import DerbyCore
import XCTest

@testable import DerbyApp

final class DesignAwardsPagerTests: XCTestCase {
    private func group(_ n: Int, decided: Int) -> DesignAwardGroup {
        DesignAwardGroup(
            level: .only(LevelID(Int64(n))), bodyType: .all, label: "Group \(n)",
            awards: (0..<decided).map { DecidedAward(title: "Award \($0)", winner: EntryID(Int64($0 + 1))) },
            undecidedCount: 4 - decided)
    }

    private var mixed: [DesignAwardGroup] {
        [group(1, decided: 2), group(2, decided: 0), group(3, decided: 1), group(4, decided: 0), group(5, decided: 4)]
    }

    func testStartsOnTheFirstNonEmptyGroup() {
        let pager = DesignAwardsPager(groups: [group(1, decided: 0), group(2, decided: 1)])
        XCTAssertEqual(pager.current?.label, "Group 2")
    }

    func testStartsOnTheGroupNamedByTheScene() {
        let pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(3)), .all))
        XCTAssertEqual(pager.current?.label, "Group 3")
    }

    func testEmptyNamedGroupFallsBackToTheFirstNonEmpty() {
        let pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(2)), .all))
        XCTAssertEqual(pager.current?.label, "Group 1")
    }

    func testUnknownNamedGroupFallsBackToTheFirstNonEmpty() {
        let pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(99)), .all))
        XCTAssertEqual(pager.current?.label, "Group 1")
    }

    func testNextSkipsEmptyGroups() {
        var pager = DesignAwardsPager(groups: mixed)
        XCTAssertTrue(pager.move(.next))
        XCTAssertEqual(pager.current?.label, "Group 3")
        XCTAssertTrue(pager.move(.next))
        XCTAssertEqual(pager.current?.label, "Group 5")
    }

    func testPreviousSkipsEmptyGroups() {
        var pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(5)), .all))
        XCTAssertTrue(pager.move(.previous))
        XCTAssertEqual(pager.current?.label, "Group 3")
        XCTAssertTrue(pager.move(.previous))
        XCTAssertEqual(pager.current?.label, "Group 1")
    }

    func testStopsAtBothEnds() {
        var pager = DesignAwardsPager(groups: mixed)
        XCTAssertFalse(pager.move(.previous))
        XCTAssertEqual(pager.current?.label, "Group 1")
        _ = pager.move(.next)
        _ = pager.move(.next)
        XCTAssertFalse(pager.move(.next))
        XCTAssertEqual(pager.current?.label, "Group 5")
    }

    func testNothingToShowWhenEveryGroupIsEmpty() {
        var pager = DesignAwardsPager(groups: [group(1, decided: 0), group(2, decided: 0)])
        XCTAssertNil(pager.current)
        XCTAssertFalse(pager.move(.next))
        XCTAssertNil(DesignAwardsPager(groups: []).current)
    }

    func testSingleGroupDoesNotMove() {
        var pager = DesignAwardsPager(groups: [group(1, decided: 1)])
        XCTAssertFalse(pager.move(.next))
        XCTAssertFalse(pager.move(.previous))
        XCTAssertEqual(pager.current?.label, "Group 1")
    }

    func testKeysMapToMoves() {
        XCTAssertEqual(DesignAwardsPager.move(for: .space), .next)
        XCTAssertEqual(DesignAwardsPager.move(for: .rightArrow), .next)
        XCTAssertEqual(DesignAwardsPager.move(for: .downArrow), .next)
        XCTAssertEqual(DesignAwardsPager.move(for: .leftArrow), .previous)
        XCTAssertEqual(DesignAwardsPager.move(for: .upArrow), .previous)
    }

    func testHandlingAKeyMovesTheSelection() {
        var pager = DesignAwardsPager(groups: mixed)
        XCTAssertTrue(pager.handle(.space))
        XCTAssertEqual(pager.current?.label, "Group 3")
        XCTAssertTrue(pager.handle(.leftArrow))
        XCTAssertEqual(pager.current?.label, "Group 1")
    }

    func testUpdateKeepsTheCurrentGroupWhenItStillHasAwards() {
        var pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(3)), .all))
        pager.update(groups: [group(1, decided: 1), group(3, decided: 2)])
        XCTAssertEqual(pager.current?.awards.count, 2)
        XCTAssertEqual(pager.current?.label, "Group 3")
    }

    func testUpdateMovesOffAGroupThatBecameEmpty() {
        var pager = DesignAwardsPager(groups: mixed, start: (.only(LevelID(3)), .all))
        pager.update(groups: [group(1, decided: 1), group(3, decided: 0)])
        XCTAssertEqual(pager.current?.label, "Group 1")
    }
}

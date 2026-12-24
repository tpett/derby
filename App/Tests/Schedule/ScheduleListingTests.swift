import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class ScheduleListingTests: XCTestCase {
    private let roster = [
        rosterEntry(1, number: 11),
        rosterEntry(2, number: 12),
        rosterEntry(3, number: 13, withdrawn: true),
        rosterEntry(4, number: nil),
    ]

    private func heat(
        _ id: Int, _ key: String, seq: Int, lanes: [Int64?], status: HeatStatus = .queued,
        kind: HeatKind = .scheduled, counts: Bool = true, stage: HeatStage = .main
    ) -> ScheduledHeat {
        ScheduledHeat(
            id: id, stage: stage, groupKey: key, sequence: seq, kind: kind, counts: counts,
            status: status, lanes: lanes.map { $0.map(EntryID.init) })
    }

    private func sections(_ heats: [ScheduledHeat], levels: [Level] = rosterLevels)
        -> [ScheduleSection]
    {
        ScheduleListing.sections(
            heats: heats, roster: roster, levels: levels)
    }

    func testSeparateLevelsGetOneHeadingEachInLevelOrderNotHeatOrder() {
        let result = sections([
            heat(1, "level-2", seq: 1, lanes: [1, 2, nil, nil]),
            heat(2, "level-1", seq: 2, lanes: [2, 1, nil, nil]),
        ])
        XCTAssertEqual(result.map(\.title), ["Foxes", "Hawks"])
        XCTAssertEqual(result.map(\.levelID), [LevelID(1), LevelID(2)])
    }

    func testReorderedLevelsReorderTheHeadings() {
        let swapped = [
            Level(id: LevelID(1), name: "Foxes", sortOrder: 1),
            Level(id: LevelID(2), name: "Hawks", sortOrder: 0),
        ]
        let result = sections(
            [
                heat(1, "level-1", seq: 1, lanes: [1, nil, nil, nil]),
                heat(2, "level-2", seq: 2, lanes: [2, nil, nil, nil]),
            ], levels: swapped)
        XCTAssertEqual(result.map(\.title), ["Hawks", "Foxes"])
    }

    func testMixedAndOpenGroupsHaveClassHeadingsWithOpenLast() {
        let result = sections([
            heat(1, "open", seq: 1, lanes: [1, nil, nil, nil]),
            heat(2, "official", seq: 2, lanes: [2, nil, nil, nil]),
        ])
        XCTAssertEqual(result.map(\.title), ["Official class", "Open class"])
        XCTAssertEqual(result.map(\.levelID), [nil, nil])
    }

    func testRowsFollowSequenceWithinASection() {
        let result = sections([
            heat(1, "official", seq: 5, lanes: [1, nil, nil, nil]),
            heat(2, "official", seq: 3, lanes: [2, nil, nil, nil]),
        ])
        XCTAssertEqual(result[0].rows.map(\.id), [2, 1])
        XCTAssertEqual(result[0].rows.map(\.sequence), [3, 5])
    }

    func testLaneCellsShowCarNumbersBlankLanesAndWithdrawnCars() {
        let row = sections([heat(1, "official", seq: 1, lanes: [1, nil, 3, 4])])[0].rows[0]
        XCTAssertEqual(row.cells.map(\.text), ["#11", "—", "#13", "No number"])
        XCTAssertEqual(row.cells.map(\.isWithdrawn), [false, false, true, false])
    }

    func testOnlyQueuedHeatsCanBeChanged() {
        for status in HeatStatus.allCases {
            let row = sections([heat(1, "official", seq: 1, lanes: [1, nil], status: status)])[0]
                .rows[0]
            XCTAssertEqual(row.isQueued, status == .queued, "\(status)")
        }
    }

    func testProgressCountsDoneHeatsAndLeavesVoidedOnesOut() {
        let result = sections([
            heat(1, "official", seq: 1, lanes: [1], status: .done),
            heat(2, "official", seq: 2, lanes: [1], status: .voided),
            heat(3, "official", seq: 3, lanes: [1], status: .queued),
            heat(4, "official", seq: 4, lanes: [1], status: .running),
        ])
        XCTAssertEqual(result[0].run, 1)
        XCTAssertEqual(result[0].total, 3)
        XCTAssertEqual(result[0].rows.count, 4)
    }

    func testOnlyMainStageHeatsAreListed() {
        let result = sections([
            heat(1, "official", seq: 1, lanes: [1]),
            heat(2, "champion", seq: 2, lanes: [1], stage: .champion),
            heat(3, "official", seq: 3, lanes: [1], stage: .runoff),
        ])
        XCTAssertEqual(result.flatMap(\.rows).map(\.id), [1])
    }

    func testOneOffHeatsAreMarkedAndKeepTheirCountingFlag() {
        let row = sections([
            heat(1, "official", seq: 1, lanes: [1], kind: .oneOff, counts: false)
        ])[0].rows[0]
        XCTAssertTrue(row.isOneOff)
        XCTAssertFalse(row.counts)
    }

    func testNoHeatsMeansNoSections() {
        XCTAssertEqual(sections([]), [])
    }
}

import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class ChampionConfirmationTests: XCTestCase {
    private let levels = [
        Level(id: LevelID(2), name: "Hawks", sortOrder: 1),
        Level(id: LevelID(1), name: "Foxes", sortOrder: 0),
        Level(id: LevelID(3), name: "Retired", sortOrder: 2, enabled: false),
    ]

    private func finalist(_ entry: Int64, level: Int64) -> Finalist {
        Finalist(entry: EntryID(entry), level: LevelID(level), place: 1)
    }

    private func selection(
        _ finalists: [Finalist], unsettled: [UnsettledLevel] = [], without: [Int64] = []
    ) -> FinalistSelection {
        FinalistSelection(
            finalists: finalists, unsettled: unsettled, levelsWithoutFinalists: without.map(LevelID.init))
    }

    private func heat(_ id: Int, _ status: HeatStatus) -> ScheduledHeat {
        ScheduledHeat(
            id: id, stage: .champion, groupKey: "champion", sequence: id, kind: .scheduled,
            counts: true, status: status, lanes: [nil, nil, nil, nil])
    }

    private func make(
        _ selection: FinalistSelection, heats: [ScheduledHeat] = [], lanes: Int = 4
    ) -> ChampionConfirmation {
        ChampionConfirmation.make(
            selection: selection, levels: levels, laneCount: lanes, championHeats: heats)
    }

    func testUnsettledLevelsAreListedWithEveryReasonInPlainWords() {
        let result = make(
            selection(
                [finalist(1, level: 1), finalist(2, level: 2)],
                unsettled: [
                    UnsettledLevel(level: LevelID(2), reasons: [.unfinished, .tied]),
                    UnsettledLevel(level: LevelID(1), reasons: [.voided]),
                ]))
        XCTAssertEqual(
            result.unsettled,
            [
                .init(levelName: "Foxes", reasons: ["A heat was voided"]),
                .init(
                    levelName: "Hawks",
                    reasons: ["Cars still have heats to run", "A tie is not settled"]),
            ])
        XCTAssertEqual(result.title, "Some levels are not settled")
        XCTAssertEqual(result.confirmLabel, "Build anyway")
    }

    func testFinalistCountPerEnabledLevelFollowsLevelOrderAndShowsZero() {
        let result = make(
            selection(
                [finalist(1, level: 1), finalist(2, level: 1), finalist(3, level: 2)]))
        XCTAssertEqual(result.levels.map(\.levelName), ["Foxes", "Hawks"])
        XCTAssertEqual(result.levels.map(\.finalists), [2, 1])
        XCTAssertEqual(result.levels.map(\.text), ["Foxes: 2 finalists", "Hawks: 1 finalist"])
        XCTAssertEqual(result.finalistCount, 3)
    }

    func testHeatCountFollowsFinalistsAndLanes() {
        let two = selection([finalist(1, level: 1), finalist(2, level: 2)])
        XCTAssertEqual(make(two, lanes: 4).heatCount, 4)
        XCTAssertEqual(make(two, lanes: 2).heatCount, 2)
        let five = selection((1...5).map { finalist(Int64($0), level: 1) })
        XCTAssertEqual(make(five, lanes: 4).heatCount, 5)
    }

    func testSmallFinalWarnsAndNamesTheLevelsWithoutFinalists() {
        let result = make(
            selection([finalist(1, level: 1), finalist(2, level: 1)], without: [2]))
        XCTAssertEqual(
            result.smallFinalWarning, "Small final: no finalist from Hawks. Only 2 cars will race.")
    }

    func testFullFieldHasNoSmallFinalWarning() {
        let result = make(selection([finalist(1, level: 1), finalist(2, level: 2)]))
        XCTAssertNil(result.smallFinalWarning)
    }

    func testRebuildOverUnracedHeatsSaysTheyAreDeleted() {
        let result = make(
            selection([finalist(1, level: 1)]), heats: (1...4).map { heat($0, .queued) })
        XCTAssertEqual(
            result.rebuildWarning, "Building again deletes the 4 champion heats that have not run.")
        XCTAssertEqual(result.title, "Build the champion race again?")
        XCTAssertEqual(result.confirmLabel, "Rebuild champion race")
    }

    func testRebuildOverRacedHeatsSaysTheyAreVoidedAndRunsKept() {
        let result = make(
            selection([finalist(1, level: 1)]), heats: (1...4).map { heat($0, .done) })
        XCTAssertEqual(
            result.rebuildWarning,
            "Building again voids the 4 champion heats already raced. Their runs are kept but leave the champion standings."
        )
    }

    func testRebuildOverAMixSaysBoth() {
        let result = make(
            selection([finalist(1, level: 1)]),
            heats: [heat(1, .done), heat(2, .queued), heat(3, .queued)])
        XCTAssertEqual(
            result.rebuildWarning,
            "Building again deletes 2 champion heats that have not run and voids 1 already raced. Raced runs are kept but leave the champion standings."
        )
    }

    func testVoidedChampionHeatsDoNotCountAsARace() {
        let result = make(
            selection([finalist(1, level: 1)]), heats: (1...4).map { heat($0, .voided) })
        XCTAssertNil(result.rebuildWarning)
    }

    func testBannerListsWhoChangedByCarNumber() {
        let roster = [rosterEntry(1, number: 11), rosterEntry(2, number: 12), rosterEntry(3, number: nil)]
        let banner = ChampionFinalistBanner.make(
            change: FinalistChange(added: [EntryID(2), EntryID(3)], removed: [EntryID(1)]),
            roster: roster)
        XCTAssertEqual(
            banner?.headline,
            "Who should be a finalist changed. The champion race was not changed.")
        XCTAssertEqual(
            banner?.details,
            ["Now a finalist: #12, a car without a number", "No longer a finalist: #11"])
    }

    func testNoChangeMeansNoBanner() {
        XCTAssertNil(ChampionFinalistBanner.make(change: nil, roster: []))
    }
}

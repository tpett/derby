import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class ChampionScheduleListingTests: XCTestCase {
    private let roster = [rosterEntry(1, number: 11), rosterEntry(2, number: 12)]

    private func heat(
        _ id: Int, seq: Int, status: HeatStatus = .queued, stage: HeatStage = .champion
    ) -> ScheduledHeat {
        ScheduledHeat(
            id: id, stage: stage, groupKey: "champion", sequence: seq, kind: .scheduled,
            counts: true, status: status, lanes: [EntryID(1), EntryID(2), nil, nil])
    }

    func testChampionHeatsGetTheirOwnHeadingInRunOrder() throws {
        let section = try XCTUnwrap(
            ScheduleListing.championSection(
                heats: [heat(2, seq: 7), heat(1, seq: 6), heat(3, seq: 8, stage: .main)],
                roster: roster))
        XCTAssertEqual(section.title, "Champion race")
        XCTAssertEqual(section.id, "champion")
        XCTAssertNil(section.levelID)
        XCTAssertEqual(section.rows.map(\.id), [1, 2])
        XCTAssertEqual(section.rows[0].cells.map(\.text), ["#11", "#12", "—", "—"])
    }

    func testProgressCountsDoneHeatsAndIgnoresVoidedOnes() throws {
        let section = try XCTUnwrap(
            ScheduleListing.championSection(
                heats: [
                    heat(1, seq: 1, status: .voided), heat(2, seq: 2, status: .done),
                    heat(3, seq: 3),
                ], roster: roster))
        XCTAssertEqual(section.run, 1)
        XCTAssertEqual(section.total, 2)
        XCTAssertEqual(section.rows.count, 3)
    }

    func testNoChampionHeatsMeansNoSection() {
        XCTAssertNil(
            ScheduleListing.championSection(
                heats: [heat(1, seq: 1, stage: .main), heat(2, seq: 2, stage: .championRunoff)],
                roster: roster))
    }

    @MainActor
    func testScheduleModelExposesTheChampionSectionAfterABuild() async throws {
        try await withSettingsFixture { f in
            try f.raceMainCar(1, level: 1)
            let champion = ChampionModel(engine: f.engine)
            let schedule = ScheduleModel(engine: f.engine)
            XCTAssertNil(schedule.championSection)
            champion.requestBuild()
            XCTAssertEqual(schedule.championSection?.rows.count, 4)
            let championIDs = Set(f.championHeats.map(\.id))
            XCTAssertTrue(
                Set(schedule.sections.flatMap(\.rows).map(\.id)).isDisjoint(with: championIDs))
        }
    }
}

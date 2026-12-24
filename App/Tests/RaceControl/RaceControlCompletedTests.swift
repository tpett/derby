import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlCompletedTests: XCTestCase {
    func testCompletedHeatsListNewestFirstWithTheirTimesAndPlaces() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            XCTAssertTrue(m.completed.isEmpty)
            await m.stageAndAccept(["3.4", "3.1", "3.2", "3.3"])
            await m.stageAndAccept()
            let ids = f.heats.prefix(2).map(\.id)
            XCTAssertEqual(m.completed.map(\.id), [ids[1], ids[0]])
            let older = m.completed[1]
            XCTAssertEqual(older.cells.map(\.time), ["3.400", "3.100", "3.200", "3.300"])
            XCTAssertEqual(older.cells.map(\.place), [4, 1, 2, 3])
            XCTAssertEqual(older.title, "Heat 1 of 4")
            XCTAssertEqual(older.status, .done)
        }
    }

    func testUnfinishedLanesReadAsTheirOutcome() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.1", "", "", "3.4"])
            m.setOutcome(lane: 2, .dnf)
            m.setOutcome(lane: 3, .jumpedRail)
            m.accept()
            XCTAssertEqual(m.completed[0].cells.map(\.time), ["3.100", "DNF", "Jumped rail", "3.400"])
            XCTAssertEqual(m.completed[0].cells.map(\.place), [1, nil, nil, 2])
        }
    }

    func testEditingTimesChangesTheRunsInPlaceAndRecomputesPlaces() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            XCTAssertEqual(m.editingHeat, id)
            XCTAssertEqual(m.editDraft(lane: 2).time, "3.200")
            m.setEditTime(lane: 2, "3.05")
            XCTAssertEqual(m.editedCells(heat: id).map(\.place), [2, 1, 3, 4])
            XCTAssertNil(m.editBlocker)
            let before = f.runs(heat: id)
            m.saveEdit()
            XCTAssertNil(m.editingHeat)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 2 }?.timeUs, 3_050_000)
            XCTAssertEqual(f.runs(heat: id).count, before.count)
            XCTAssertEqual(m.completed[0].cells.map(\.place), [2, 1, 3, 4])
        }
    }

    func testChangingAnOutcomeInTheEditorIsSaved() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditOutcome(lane: 3, .dnf)
            m.setEditTime(lane: 3, "")
            m.saveEdit()
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 3 }?.outcome, .dnf)
            XCTAssertNil(f.runs(heat: id).first { $0.lane == 3 }?.timeUs)
        }
    }

    func testAnInvalidEditBlocksTheWholeSaveBeforeAnyLaneIsWritten() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditTime(lane: 1, "2.9")
            m.setEditTime(lane: 2, "fast")
            XCTAssertEqual(m.editBlocker, "Lane 2: enter a time such as 3.1234.")
            m.saveEdit()
            XCTAssertEqual(m.editingHeat, id)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 1 }?.timeUs, 3_100_000)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testCancellingTheEditorKeepsTheOldTimes() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditTime(lane: 1, "2.9")
            m.cancelEdit()
            XCTAssertNil(m.editingHeat)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 1 }?.timeUs, 3_100_000)
            m.beginEdit(heat: id)
            XCTAssertEqual(m.editDraft(lane: 1).time, "3.100")
        }
    }

    func testOnlyACompletedHeatCanBeEdited() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            try f.engine.voidHeat(id)
            m.beginEdit(heat: id)
            XCTAssertNil(m.editingHeat)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testVoidingAHeatKeepsItListedWithARestoreAndRestoringBringsItBack() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            XCTAssertTrue(m.completed[0].canVoid)
            XCTAssertFalse(m.completed[0].canRestore)
            m.voidHeat(id)
            XCTAssertEqual(f.heat(id)?.status, .voided)
            XCTAssertEqual(m.completed[0].status, .voided)
            XCTAssertTrue(m.completed[0].canRestore)
            XCTAssertFalse(m.completed[0].canEditTimes)
            XCTAssertFalse(m.completed[0].canRerun)
            m.restoreHeat(id)
            XCTAssertEqual(f.heat(id)?.status, .done)
            XCTAssertEqual(m.completed[0].status, .done)
        }
    }

    func testRerunningOneCarBuildsAOneOffWithThatCarInTheSameLane() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let done = f.heats[0]
            let car = try XCTUnwrap(done.lanes[2])
            m.rerunCar(car, in: done.id)
            let made = try XCTUnwrap(f.heats.first { $0.kind == .oneOff })
            XCTAssertEqual(made.lanes, [nil, nil, car, nil])
            XCTAssertEqual(made.counts, done.counts)
            XCTAssertEqual(m.next?.id, made.id)
        }
    }

    func testAHeatThatWasNeverRunIsNotListedAsCompleted() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            try f.engine.skipHeat(f.heats[3].id)
            XCTAssertTrue(m.completed.isEmpty)
        }
    }

    func testSummaryNamesEveryLanesCarTimeAndPlace() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageNext()
            m.type(["3.1", "", "", "3.4"])
            m.setOutcome(lane: 2, .dnf)
            m.setOutcome(lane: 3, .jumpedRail)
            m.accept()
            let cars = m.completed[0].cells.map(\.car)
            XCTAssertEqual(
                m.completed[0].summary,
                "Lane 1 \(cars[0]), 3.100, 1st; Lane 2 \(cars[1]), DNF; "
                    + "Lane 3 \(cars[2]), Jumped rail; Lane 4 \(cars[3]), 3.400, 2nd")
        }
    }

    func testLanesStartHiddenAndToggleOpen() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            XCTAssertFalse(m.isExpanded(heat: id))
            m.toggleExpanded(heat: id)
            XCTAssertTrue(m.isExpanded(heat: id))
            m.toggleExpanded(heat: id)
            XCTAssertFalse(m.isExpanded(heat: id))
        }
    }

    func testEditingOrSwappingAHeatShowsItsLanes() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            XCTAssertTrue(m.isExpanded(heat: id))
            m.toggleExpanded(heat: id)
            m.cancelEdit()
            XCTAssertFalse(m.isExpanded(heat: id))
            m.beginSwap(heat: id)
            XCTAssertTrue(m.isExpanded(heat: id))
        }
    }
}

import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlAtomicEditTests: XCTestCase {
    func testSavingSeveralLanesIsOneCommandInOneAuditGroup() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditTime(lane: 1, "2.9")
            m.setEditTime(lane: 2, "2.8")
            m.setEditOutcome(lane: 3, .dnf)
            m.saveEdit()
            let rows = try f.store.auditEntries().filter { $0.command.hasPrefix("edit-run") }
            XCTAssertEqual(Set(rows.map(\.command)), ["edit-runs"])
            XCTAssertEqual(Set(rows.map(\.groupID)).count, 1)
            XCTAssertEqual(f.runs(heat: id).map(\.timeUs), [2_900_000, 2_800_000, nil, 3_400_000])
        }
    }

    func testARefusedSaveKeepsTheEditorOpenWithTheOldTimesStored() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            let id = f.heats[0].id
            m.beginEdit(heat: id)
            m.setEditTime(lane: 1, "2.9")
            try await f.store.database.write {
                try $0.execute(sql: "DELETE FROM run WHERE heat_id = ? AND lane = 2", arguments: [id])
            }
            m.setEditTime(lane: 2, "2.8")
            m.saveEdit()
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertEqual(m.editingHeat, id)
            XCTAssertEqual(f.runs(heat: id).first { $0.lane == 1 }?.timeUs, 3_100_000)
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

@MainActor
struct DisplayCommandTests {
    @Test func theInitialSceneIsWelcomeWithoutAHold() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.display.displayScene == .welcome)
            #expect(h.engine.snapshot.display.manualHold == false)
        }
    }

    @Test func theSceneSurvivesReopening() async throws {
        try await withEngine { h in
            let scene = DisplayScene.standings(.level(LevelID(2)))
            try h.engine.setDisplayScene(scene, manualHold: true)
            let folder = h.store.folder
            try h.store.close()
            let reopenedStore = try EventStore.open(at: folder)
            defer { try? reopenedStore.close() }
            let reopened = try RaceEngine(store: reopenedStore)
            #expect(reopened.snapshot.display.displayScene == scene)
            #expect(reopened.snapshot.display.manualHold)
        }
    }

    @Test(arguments: [
        DisplayScene.nowRacing, .heatResult, .upNext, .podium(.champion),
        .designAwards(level: .only(LevelID(1)), bodyType: .all),
    ])
    func everySceneIsStoredAndReadBack(scene: DisplayScene) async throws {
        try await withEngine { h in
            try h.engine.setDisplayScene(scene, manualHold: false)
            #expect(h.engine.snapshot.display.displayScene == scene)
            #expect(h.engine.snapshot.display.manualHold == false)
        }
    }

    @Test func aChangeWritesOneAuditGroupOnTheDisplayRow() async throws {
        try await withEngine { h in
            try h.engine.setDisplayScene(.nowRacing, manualHold: true)
            let rows = try h.auditRows()
            #expect(rows.map(\.entity) == ["display_state", "display_state"])
            #expect(Set(rows.map(\.command)) == ["set-display-scene"])
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(Set(rows.compactMap(\.field)) == ["scene", "manual_hold"])
        }
    }

    @Test func settingTheSameSceneWritesNothing() async throws {
        try await withEngine { h in
            try h.engine.setDisplayScene(.welcome, manualHold: false)
            #expect(try h.auditRows().isEmpty)
        }
    }

    @Test func onlyTheChangedFieldsAreAudited() async throws {
        try await withEngine { h in
            try h.engine.setDisplayScene(.upNext, manualHold: false)
            try h.engine.setDisplayScene(.upNext, manualHold: true)
            #expect(try h.auditRows().compactMap(\.field) == ["scene", "manual_hold"])
        }
    }

    @Test func parametersAreAuditedWhenTheyChange() async throws {
        try await withEngine { h in
            try h.engine.setDisplayScene(.standings(.open), manualHold: false)
            try h.engine.setDisplayScene(.standings(.champion), manualHold: false)
            let fields = try h.auditRows().compactMap(\.field)
            #expect(fields == ["scene", "scene_parameters", "scene_parameters"])
        }
    }

    @Test func anUnreadableStoredSceneShowsWelcome() async throws {
        try await withEngine { h in
            try h.store.perform("seed", at: at(1)) { tx in
                let row = DisplayStateRecord(scene: "mystery", sceneParameters: "x", manualHold: true)
                try tx.update(
                    row, changes: [FieldChange(field: "scene", old: nil, new: "mystery")],
                    reason: nil)
            }
            try h.engine.reload()
            #expect(h.engine.snapshot.display.displayScene == .welcome)
        }
    }
}

import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineSnapshotTests {
    @Test func startsWithTheStoredEvent() throws {
        try withEngine { h in
            let snapshot = h.engine.snapshot
            #expect(snapshot.event.troopLine == nil)
            #expect(snapshot.event.logoURL == nil)
            #expect(snapshot.display == DisplayStateSnapshot(scene: "welcome"))
            #expect(snapshot.settings == Settings())
            #expect(snapshot.levels.map(\.name) == Level.defaults.map(\.name))
            #expect(snapshot.levels.map(\.id) == (1...5).map { LevelID(Int64($0)) })
            #expect(snapshot.racingStarted == false)
        }
    }

    @Test func aReopenedEngineSeesWhatAnEarlierOneCommitted() throws {
        try withEngine { h in
            try h.engine.setTitle("Persisted")
            let reopened = try RaceEngine(store: h.store)
            #expect(reopened.snapshot == h.engine.snapshot)
        }
    }

    @Test func reloadPicksUpChangesMadeThroughTheStore() throws {
        try withEngine { h in
            try h.store.perform("outside", at: at(1)) { tx in
                try tx.update(
                    EventRecord(title: "Outside"),
                    changes: [FieldChange(field: "title", old: "", new: "Outside")], reason: nil)
            }
            #expect(h.engine.snapshot.event.title == "Worthy Derby")
            try h.engine.reload()
            #expect(h.engine.snapshot.event.title == "Outside")
        }
    }

    @Test func aFailedCommandLeavesTheSnapshotUntouched() throws {
        try withEngine { h in
            let before = h.engine.snapshot
            #expect(throws: EngineError.titleTooLong(length: 41)) {
                try h.engine.setTitle(String(repeating: "x", count: 41))
            }
            #expect(h.engine.snapshot == before)
        }
    }

    @Test func theSnapshotIsAnImmutableSendableValue() throws {
        try withEngine { h in
            let held = h.engine.snapshot
            try h.engine.setTitle("Changed")
            #expect(held.event.title == "Worthy Derby")
            let sendable: any Sendable = held
            #expect(sendable is EngineSnapshot)
        }
    }
}

import DerbyCore
import Foundation
import Testing

@testable import DerbyStore

struct AuditReadTests {
    @Test func aFreshEventHasNoAuditEntries() throws {
        try withStore { store in
            let entries = try store.auditEntries()
            #expect(entries.isEmpty)
        }
    }

    @Test func returnsEveryRowOldestFirstWithItsGroup() throws {
        try withStore { store in
            for (index, title) in ["One", "Two", "Three"].enumerated() {
                try store.perform("set-title", at: at(Int64(10 + index)), groupID: "g\(index)") { tx in
                    var event = try tx.eventRecord()
                    let old = event.title
                    event.title = title
                    try tx.update(
                        event, changes: [FieldChange(field: "title", old: old, new: title)],
                        reason: nil)
                }
            }
            let entries = try store.auditEntries()
            #expect(entries.map(\.groupID) == ["g0", "g1", "g2"])
            #expect(entries.map(\.new) == ["One", "Two", "Three"])
            #expect(entries.map(\.id) == entries.map(\.id).sorted { ($0 ?? 0) < ($1 ?? 0) })
        }
    }
}

struct WelcomeTimesStorageTests {
    @Test func welcomeTextRoundTripsAsPlainText() throws {
        try withStore { store in
            try store.perform("seed", at: at(1)) { tx in
                var event = try tx.eventRecord()
                event.welcomeCheckin = "after lunch"
                event.welcomeRacing = "1:30 pm"
                event.welcomeAwards = nil
                try tx.update(
                    event, changes: [FieldChange(field: "welcome_checkin", old: nil, new: "after lunch")],
                    reason: nil)
            }
            let stored = try store.loadEngineState().event
            #expect(stored.welcomeCheckin == "after lunch")
            #expect(stored.welcomeRacing == "1:30 pm")
            #expect(stored.welcomeAwards == nil)
        }
    }

    @Test func aNewEventHasNoWelcomeText() throws {
        try withStore { store in
            let event = try store.loadEngineState().event
            #expect(event.welcomeCheckin == nil)
            #expect(event.welcomeRacing == nil)
            #expect(event.welcomeAwards == nil)
        }
    }
}

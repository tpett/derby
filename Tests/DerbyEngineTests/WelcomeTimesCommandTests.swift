import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct WelcomeTimesCommandTests {
    @Test func storesTrimmedPlainTextAndPublishesIt() async throws {
        try await withEngine { h in
            try h.engine.setWelcomeTimes(
                WelcomeTimes(checkin: " 9:00 am ", racing: "after lunch", awards: "4 pm"))
            #expect(
                h.engine.snapshot.event.welcomeTimes
                    == WelcomeTimes(checkin: "9:00 am", racing: "after lunch", awards: "4 pm"))
            #expect(try h.eventRecord().welcomeRacing == "after lunch")
        }
    }

    @Test func blankTextClearsTheField() async throws {
        try await withEngine { h in
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "9", racing: "10", awards: "11"))
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "  ", racing: "10", awards: ""))
            #expect(
                h.engine.snapshot.event.welcomeTimes
                    == WelcomeTimes(checkin: nil, racing: "10", awards: nil))
        }
    }

    @Test func aNewEventHasNoWelcomeTimes() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.event.welcomeTimes == WelcomeTimes())
        }
    }

    @Test func oneAuditRowPerChangedFieldOnly() async throws {
        try await withEngine(now: at(700)) { h in
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "9", racing: "10", awards: nil))
            let first = try h.auditRows().count
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "9", racing: "11", awards: nil))
            let rows = try Array(h.auditRows().dropFirst(first))
            #expect(rows.map(\.field) == ["welcome_racing"])
            #expect(rows.map(\.old) == ["10"])
            #expect(rows.map(\.new) == ["11"])
        }
    }

    @Test func savingUnchangedTextWritesNothing() async throws {
        try await withEngine { h in
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "9", racing: nil, awards: nil))
            let before = try h.auditRows().count
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "9", racing: nil, awards: nil))
            #expect(try h.auditRows().count == before)
        }
    }

    @Test(arguments: [1, 40]) func acceptsTextOfTheLegalLengths(length: Int) async throws {
        try await withEngine { h in
            let text = String(repeating: "x", count: length)
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: text, racing: nil, awards: nil))
            #expect(h.engine.snapshot.event.welcomeTimes.checkin == text)
        }
    }

    @Test func rejectsTextOverFortyCharactersAndChangesNothing() async throws {
        try await withEngine { h in
            try h.engine.setWelcomeTimes(WelcomeTimes(checkin: "keep", racing: nil, awards: nil))
            let before = try h.auditRows().count
            #expect(throws: EngineError.welcomeTimeTooLong(length: 41)) {
                try h.engine.setWelcomeTimes(
                    WelcomeTimes(
                        checkin: "new", racing: nil, awards: String(repeating: "x", count: 41)))
            }
            #expect(h.engine.snapshot.event.welcomeTimes.checkin == "keep")
            #expect(try h.auditRows().count == before)
        }
    }
}

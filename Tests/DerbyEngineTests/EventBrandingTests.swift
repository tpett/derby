import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct TitleCommandTests {
    @Test func storesTheTrimmedTitleAndPublishesItInTheSnapshot() throws {
        try withEngine { h in
            try h.engine.setTitle("  Spring Derby \n")
            #expect(h.engine.snapshot.event.title == "Spring Derby")
            #expect(try h.eventRecord().title == "Spring Derby")
        }
    }

    @Test(arguments: [1, 40]) func acceptsTitlesOfTheLegalLengths(length: Int) throws {
        try withEngine { h in
            let title = String(repeating: "x", count: length)
            try h.engine.setTitle(title)
            #expect(h.engine.snapshot.event.title == title)
        }
    }

    @Test func rejectsATitleOverFortyCharactersAndChangesNothing() throws {
        try withEngine { h in
            try h.engine.setTitle("Keep me")
            let before = try h.auditRows().count
            #expect(throws: EngineError.titleTooLong(length: 41)) {
                try h.engine.setTitle(String(repeating: "x", count: 41))
            }
            #expect(h.engine.snapshot.event.title == "Keep me")
            #expect(try h.eventRecord().title == "Keep me")
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func countsCharactersNotBytesAndTrimsBeforeCounting() throws {
        try withEngine { h in
            let padded = "  " + String(repeating: "é", count: 40) + "  "
            try h.engine.setTitle(padded)
            #expect(h.engine.snapshot.event.title.count == 40)
            let emoji = String(repeating: "🚗", count: 40)
            try h.engine.setTitle(emoji)
            #expect(h.engine.snapshot.event.title == emoji)
        }
    }

    @Test(arguments: ["", "   ", " \n\t "]) func aClearedTitleReturnsToTheDefault(
        cleared: String
    ) throws {
        try withEngine { h in
            try h.engine.setTitle("Custom")
            try h.engine.setTitle(cleared)
            #expect(h.engine.snapshot.event.title == "Worthy Derby")
            #expect(try h.eventRecord().title == "Worthy Derby")
        }
    }

    @Test func aFreshEventShowsTheDefaultTitle() throws {
        try withEngine { h in
            #expect(h.engine.snapshot.event.title == "Worthy Derby")
        }
    }

    @Test func auditsTheChangeWithCommandTimeAndOldAndNewValue() throws {
        try withEngine(clock: { at(777) }) { h in
            try h.engine.setTitle("First")
            try h.engine.setTitle("Second")
            let rows = try h.auditRows()
            #expect(rows.count == 2)
            #expect(rows[1].command == "set-title")
            #expect(rows[1].at == at(777))
            #expect(rows[1].entity == "event")
            #expect(rows[1].field == "title")
            #expect(rows[1].old == "First")
            #expect(rows[1].new == "Second")
        }
    }

    @Test func settingTheSameTitleWritesNoAuditRow() throws {
        try withEngine { h in
            try h.engine.setTitle("Same")
            try h.engine.setTitle("  Same ")
            #expect(try h.auditRows().count == 1)
        }
    }
}

@MainActor
struct TroopLineCommandTests {
    @Test func storesTheTrimmedLineAndPublishesIt() throws {
        try withEngine { h in
            try h.engine.setTroopLine("  Troop TX-2456 ")
            #expect(h.engine.snapshot.event.troopLine == "Troop TX-2456")
            #expect(try h.eventRecord().troopLine == "Troop TX-2456")
        }
    }

    @Test(arguments: [1, 40]) func acceptsLinesOfTheLegalLengths(length: Int) throws {
        try withEngine { h in
            let line = String(repeating: "t", count: length)
            try h.engine.setTroopLine(line)
            #expect(h.engine.snapshot.event.troopLine == line)
        }
    }

    @Test func rejectsALineOverFortyCharactersAndChangesNothing() throws {
        try withEngine { h in
            try h.engine.setTroopLine("Keep")
            #expect(throws: EngineError.troopLineTooLong(length: 41)) {
                try h.engine.setTroopLine(String(repeating: "t", count: 41))
            }
            #expect(h.engine.snapshot.event.troopLine == "Keep")
            #expect(try h.eventRecord().troopLine == "Keep")
        }
    }

    @Test(arguments: ["", "  ", "\n"]) func anEmptyLineIsStoredAsNoLine(empty: String) throws {
        try withEngine { h in
            try h.engine.setTroopLine("Troop 1")
            try h.engine.setTroopLine(empty)
            #expect(h.engine.snapshot.event.troopLine == nil)
            #expect(try h.eventRecord().troopLine == nil)
        }
    }

    @Test func clearingAnAlreadyEmptyLineWritesNoAuditRow() throws {
        try withEngine { h in
            try h.engine.setTroopLine("")
            #expect(try h.auditRows().isEmpty)
        }
    }

    @Test func auditsTheChange() throws {
        try withEngine { h in
            try h.engine.setTroopLine("Troop 1")
            try h.engine.setTroopLine("")
            let rows = try h.auditRows()
            #expect(rows.map(\.command) == ["set-troop-line", "set-troop-line"])
            #expect(rows[1].field == "troop_line")
            #expect(rows[1].old == "Troop 1")
            #expect(rows[1].new == nil)
        }
    }
}

@MainActor
struct LogoCommandTests {
    @Test func copiesThePNGIntoBrandingAndPublishesItsURL() throws {
        try withEngine { h in
            let data = pngData()
            let source = try h.writeFile("troop.png", data)
            try h.engine.setLogo(from: source)

            let files = try h.brandingFiles()
            #expect(files.count == 1)
            let stored = try #require(h.engine.snapshot.event.logoURL)
            #expect(
                stored.deletingLastPathComponent().standardizedFileURL.path
                    == h.store.brandingFolder.standardizedFileURL.path)
            #expect(try Data(contentsOf: stored) == data)
            #expect(try h.eventRecord().logoFile == "branding/\(files[0])")
            #expect(stored != source)
        }
    }

    @Test func eachLogoGetsANewNameAndTheSupersededFileIsRemoved() throws {
        try withEngine { h in
            let source = try h.writeFile("troop.png", pngData())
            try h.engine.setLogo(from: source)
            let first = try h.brandingFiles()
            try h.engine.setLogo(from: source)
            let second = try h.brandingFiles()
            #expect(first.count == 1 && second.count == 1)
            #expect(first != second)
        }
    }

    @Test func aFileThatIsNotAPNGIsRejectedAndChangesNothing() throws {
        try withEngine { h in
            let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + [UInt8](repeating: 0, count: 60))
            let source = try h.writeFile("logo.png", jpeg)
            #expect(throws: EngineError.logoNotPNG) { try h.engine.setLogo(from: source) }
            #expect(try h.brandingFiles().isEmpty)
            #expect(h.engine.snapshot.event.logoURL == nil)
            #expect(try h.auditRows().isEmpty)
        }
    }

    @Test func aPNGSignatureWithoutAHeaderChunkIsRejected() throws {
        try withEngine { h in
            let source = try h.writeFile(
                "short.png", Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
            #expect(throws: EngineError.logoNotPNG) { try h.engine.setLogo(from: source) }
        }
    }

    @Test func aLogoOverTenMegabytesIsRejected() throws {
        try withEngine { h in
            let limit = 10 * 1024 * 1024
            let big = try h.writeFile("big.png", pngData(totalBytes: limit + 1))
            #expect(throws: EngineError.logoTooLarge(bytes: limit + 1)) {
                try h.engine.setLogo(from: big)
            }
            #expect(try h.brandingFiles().isEmpty)
            #expect(try h.auditRows().isEmpty)
        }
    }

    @Test func aLogoOfExactlyTenMegabytesIsAccepted() throws {
        try withEngine { h in
            let exact = try h.writeFile("exact.png", pngData(totalBytes: 10 * 1024 * 1024))
            try h.engine.setLogo(from: exact)
            #expect(h.engine.snapshot.event.logoURL != nil)
        }
    }

    @Test func aMissingSourceIsReportedAsUnreadable() throws {
        try withEngine { h in
            let missing = h.scratch.appendingPathComponent("nope.png")
            #expect(throws: EngineError.logoUnreadable) { try h.engine.setLogo(from: missing) }
        }
    }

    @Test func removingTheLogoClearsItAndDeletesTheFile() throws {
        try withEngine { h in
            try h.engine.setLogo(from: try h.writeFile("troop.png", pngData()))
            try h.engine.removeLogo()
            #expect(h.engine.snapshot.event.logoURL == nil)
            #expect(try h.eventRecord().logoFile == nil)
            #expect(try h.brandingFiles().isEmpty)
        }
    }

    @Test func removingWhenThereIsNoLogoWritesNothing() throws {
        try withEngine { h in
            try h.engine.removeLogo()
            #expect(try h.auditRows().isEmpty)
        }
    }

    @Test func auditsSettingAndRemovingTheLogo() throws {
        try withEngine { h in
            try h.engine.setLogo(from: try h.writeFile("troop.png", pngData()))
            let name = try #require(try h.eventRecord().logoFile)
            try h.engine.removeLogo()
            let rows = try h.auditRows()
            #expect(rows.map(\.command) == ["set-logo", "remove-logo"])
            #expect(rows[0].field == "logo_file")
            #expect(rows[0].old == nil)
            #expect(rows[0].new == name)
            #expect(rows[1].old == name)
            #expect(rows[1].new == nil)
        }
    }

    @Test(arguments: ["../outside.png", "/etc/hosts", "photos/1.jpg", "branding/../../x.png"])
    func aStoredLogoPathOutsideBrandingIsNeverPublished(path: String) throws {
        try withEngine { h in
            try h.store.perform("seed", at: at(1)) { tx in
                var event = EventRecord(title: "T")
                event.logoFile = path
                try tx.update(
                    event, changes: [FieldChange(field: "logo_file", old: nil, new: path)],
                    reason: nil)
            }
            try h.engine.reload()
            #expect(h.engine.snapshot.event.logoURL == nil)
        }
    }

    @Test func aLogoSymlinkEscapingBrandingIsNeverPublished() throws {
        try withEngine { h in
            let target = try h.writeFile("elsewhere.png", pngData())
            try FileManager.default.createSymbolicLink(
                at: h.store.brandingFolder.appendingPathComponent("link.png"),
                withDestinationURL: target)
            try h.store.perform("seed", at: at(1)) { tx in
                var event = EventRecord(title: "T")
                event.logoFile = "branding/link.png"
                try tx.update(
                    event,
                    changes: [FieldChange(field: "logo_file", old: nil, new: "branding/link.png")],
                    reason: nil)
            }
            try h.engine.reload()
            #expect(h.engine.snapshot.event.logoURL == nil)
        }
    }
}

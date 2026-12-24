import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct TitleCommandTests {
    @Test func storesTheTrimmedTitleAndPublishesItInTheSnapshot() async throws {
        try await withEngine { h in
            try h.engine.setTitle("  Spring Derby \n")
            #expect(h.engine.snapshot.event.title == "Spring Derby")
            #expect(try h.eventRecord().title == "Spring Derby")
        }
    }

    @Test(arguments: [1, 40]) func acceptsTitlesOfTheLegalLengths(length: Int) async throws {
        try await withEngine { h in
            let title = String(repeating: "x", count: length)
            try h.engine.setTitle(title)
            #expect(h.engine.snapshot.event.title == title)
        }
    }

    @Test func rejectsATitleOverFortyCharactersAndChangesNothing() async throws {
        try await withEngine { h in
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

    @Test func countsCharactersNotBytesAndTrimsBeforeCounting() async throws {
        try await withEngine { h in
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
    ) async throws {
        try await withEngine { h in
            try h.engine.setTitle("Custom")
            try h.engine.setTitle(cleared)
            #expect(h.engine.snapshot.event.title == "Worthy Derby")
            #expect(try h.eventRecord().title == "Worthy Derby")
        }
    }

    @Test func aFreshEventShowsTheDefaultTitle() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.event.title == "Worthy Derby")
        }
    }

    @Test func auditsTheChangeWithCommandTimeAndOldAndNewValue() async throws {
        try await withEngine(now: at(777)) { h in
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

    @Test func settingTheSameTitleWritesNoAuditRow() async throws {
        try await withEngine { h in
            try h.engine.setTitle("Same")
            try h.engine.setTitle("  Same ")
            #expect(try h.auditRows().count == 1)
        }
    }
}

@MainActor
struct TroopLineCommandTests {
    @Test func storesTheTrimmedLineAndPublishesIt() async throws {
        try await withEngine { h in
            try h.engine.setTroopLine("  Troop TX-2456 ")
            #expect(h.engine.snapshot.event.troopLine == "Troop TX-2456")
            #expect(try h.eventRecord().troopLine == "Troop TX-2456")
        }
    }

    @Test(arguments: [1, 40]) func acceptsLinesOfTheLegalLengths(length: Int) async throws {
        try await withEngine { h in
            let line = String(repeating: "t", count: length)
            try h.engine.setTroopLine(line)
            #expect(h.engine.snapshot.event.troopLine == line)
        }
    }

    @Test func rejectsALineOverFortyCharactersAndChangesNothing() async throws {
        try await withEngine { h in
            try h.engine.setTroopLine("Keep")
            #expect(throws: EngineError.troopLineTooLong(length: 41)) {
                try h.engine.setTroopLine(String(repeating: "t", count: 41))
            }
            #expect(h.engine.snapshot.event.troopLine == "Keep")
            #expect(try h.eventRecord().troopLine == "Keep")
        }
    }

    @Test(arguments: ["", "  ", "\n"]) func anEmptyLineIsStoredAsNoLine(empty: String) async throws {
        try await withEngine { h in
            try h.engine.setTroopLine("Troop 1")
            try h.engine.setTroopLine(empty)
            #expect(h.engine.snapshot.event.troopLine == nil)
            #expect(try h.eventRecord().troopLine == nil)
        }
    }

    @Test func clearingAnAlreadyEmptyLineWritesNoAuditRow() async throws {
        try await withEngine { h in
            try h.engine.setTroopLine("")
            let before = try h.auditRows().count
            try h.engine.setTroopLine("  ")
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func aFreshEventKeepsTheDefaultTroopLineUntilItIsCleared() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.event.troopLine == "Troop TX-2456")
            try h.engine.setTroopLine("")
            #expect(h.engine.snapshot.event.troopLine == nil)
        }
    }

    @Test func auditsTheChange() async throws {
        try await withEngine { h in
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

private struct Boom: Error {}

@MainActor
struct LogoCommandTests {
    @Test func copiesThePNGIntoBrandingAndPublishesItsURL() async throws {
        try await withEngine { h in
            let data = try PNGFixture.png()
            let source = try h.writeFile("troop.png", data)
            let result = try await h.engine.setLogo(from: source)

            #expect(result.cleanupIssues.isEmpty)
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

    @Test func eachLogoGetsANewNameAndTheSupersededFileIsRemoved() async throws {
        try await withEngine { h in
            let source = try h.writeFile("troop.png", try PNGFixture.png())
            try await h.engine.setLogo(from: source)
            let first = try h.brandingFiles()
            try await h.engine.setLogo(from: source)
            let second = try h.brandingFiles()
            #expect(first.count == 1 && second.count == 1)
            #expect(first != second)
        }
    }

    @Test func aJPEGIsRejectedAndChangesNothing() async throws {
        try await withEngine { h in
            let source = try h.writeFile("logo.png", try PNGFixture.jpeg())
            await #expect(throws: EngineError.logoNotPNG) { try await h.engine.setLogo(from: source) }
            let files = try h.brandingFiles()
            let rows = try h.auditRows()
            #expect(files.isEmpty)
            #expect(h.engine.snapshot.event.logoURL == nil)
            #expect(rows.isEmpty)
        }
    }

    @Test func nonImageBytesAreRejected() async throws {
        try await withEngine { h in
            let source = try h.writeFile("logo.png", Data("not an image at all".utf8))
            await #expect(throws: EngineError.logoNotPNG) { try await h.engine.setLogo(from: source) }
        }
    }

    @Test func aPNGSignatureOverGarbageIsRejectedAsCorrupt() async throws {
        try await withEngine { h in
            let bytes = PNGFixture.signature + [UInt8](repeating: 0x41, count: 200)
            let source = try h.writeFile("logo.png", Data(bytes))
            await #expect(throws: EngineError.logoCorrupt) { try await h.engine.setLogo(from: source) }
            let files = try h.brandingFiles()
            #expect(files.isEmpty)
        }
    }

    @Test func aTruncatedPNGIsRejectedAsCorrupt() async throws {
        try await withEngine { h in
            let whole = try PNGFixture.png(width: 64, height: 64, noisy: true)
            let source = try h.writeFile("logo.png", whole.prefix(whole.count / 2))
            await #expect(throws: EngineError.logoCorrupt) { try await h.engine.setLogo(from: source) }
            let files = try h.brandingFiles()
            #expect(files.isEmpty)
        }
    }

    @Test(arguments: [(4097, 1), (1, 4097)]) func anImageOver4096PixelsOnASideIsRejected(
        width: Int, height: Int
    ) async throws {
        try await withEngine { h in
            let source = try h.writeFile("wide.png", try PNGFixture.png(width: width, height: height))
            await #expect(
                throws: EngineError.logoDimensionsTooLarge(width: width, height: height)
            ) { try await h.engine.setLogo(from: source) }
            let files = try h.brandingFiles()
            #expect(files.isEmpty)
        }
    }

    @Test(arguments: [(4096, 1), (1, 4096)]) func anImageOf4096PixelsOnASideIsAccepted(
        width: Int, height: Int
    ) async throws {
        try await withEngine { h in
            let source = try h.writeFile("edge.png", try PNGFixture.png(width: width, height: height))
            try await h.engine.setLogo(from: source)
            #expect(h.engine.snapshot.event.logoURL != nil)
        }
    }

    @Test func aLogoOverTenMegabytesIsRejected() async throws {
        try await withEngine { h in
            let limit = 10 * 1024 * 1024
            let big = try h.writeFile("big.png", try PNGFixture.png(paddedTo: limit + 1))
            await #expect(throws: EngineError.logoTooLarge(bytes: limit + 1)) {
                try await h.engine.setLogo(from: big)
            }
            let files = try h.brandingFiles()
            let rows = try h.auditRows()
            #expect(files.isEmpty)
            #expect(rows.isEmpty)
        }
    }

    @Test func aLogoOfExactlyTenMegabytesIsAccepted() async throws {
        try await withEngine { h in
            let exact = try h.writeFile(
                "exact.png", try PNGFixture.png(paddedTo: 10 * 1024 * 1024))
            try await h.engine.setLogo(from: exact)
            #expect(h.engine.snapshot.event.logoURL != nil)
        }
    }

    @Test func aMissingSourceIsReportedAsUnreadable() async throws {
        try await withEngine { h in
            let missing = h.scratch.appendingPathComponent("nope.png")
            await #expect(throws: EngineError.logoUnreadable) {
                try await h.engine.setLogo(from: missing)
            }
        }
    }

    @Test func removingTheLogoClearsItAndDeletesTheFile() async throws {
        try await withEngine { h in
            try await h.engine.setLogo(from: try h.writeFile("troop.png", try PNGFixture.png()))
            let result = try h.engine.removeLogo()
            #expect(result.cleanupIssues.isEmpty)
            #expect(h.engine.snapshot.event.logoURL == nil)
            #expect(try h.eventRecord().logoFile == nil)
            #expect(try h.brandingFiles().isEmpty)
        }
    }

    @Test func removingWhenThereIsNoLogoWritesNothing() async throws {
        try await withEngine { h in
            try h.engine.removeLogo()
            let rows = try h.auditRows()
            #expect(rows.isEmpty)
        }
    }

    @Test func auditsSettingAndRemovingTheLogo() async throws {
        try await withEngine { h in
            try await h.engine.setLogo(from: try h.writeFile("troop.png", try PNGFixture.png()))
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

    @Test func aFailureRemovingTheSupersededFileIsReportedAfterTheCommit() async throws {
        try await withEngine { h in
            let source = try h.writeFile("troop.png", try PNGFixture.png())
            try await h.engine.setLogo(from: source)
            let old = try #require(try h.eventRecord().logoFile)
            h.engine.logoFiles.remove = { _ in throw Boom() }

            let result = try await h.engine.setLogo(from: source)

            let new = try #require(try h.eventRecord().logoFile)
            #expect(new != old)
            #expect(result.cleanupIssues.count == 1)
            #expect(result.cleanupIssues.first?.path == old)
            guard case .removalFailed = result.cleanupIssues.first?.reason else {
                Issue.record("expected removalFailed")
                return
            }
            #expect(try h.brandingFiles().count == 2)
        }
    }

    @Test func aFailureRemovingTheClearedFileIsReported() async throws {
        try await withEngine { h in
            try await h.engine.setLogo(from: try h.writeFile("troop.png", try PNGFixture.png()))
            let old = try #require(try h.eventRecord().logoFile)
            h.engine.logoFiles.remove = { _ in throw Boom() }
            let result = try h.engine.removeLogo()
            #expect(try h.eventRecord().logoFile == nil)
            #expect(result.cleanupIssues.map(\.path) == [old])
        }
    }

    @Test func aSupersededPathOutsideBrandingIsReportedAndLeftAlone() async throws {
        try await withEngine { h in
            let outside = h.store.photosFolder.appendingPathComponent("keep.jpg")
            try Data([1]).write(to: outside)
            try h.setStoredLogoPath("photos/keep.jpg")
            let result = try await h.engine.setLogo(
                from: try h.writeFile("troop.png", try PNGFixture.png()))
            #expect(
                result.cleanupIssues == [
                    LogoCleanupIssue(path: "photos/keep.jpg", reason: .outsideBranding)
                ])
            #expect(FileManager.default.fileExists(atPath: outside.path))
        }
    }

    @Test func aFailedTransactionRemovesTheNewFileAndKeepsTheOldLogo() async throws {
        try await withEngine { h in
            let source = try h.writeFile("troop.png", try PNGFixture.png())
            try await h.engine.setLogo(from: source)
            let old = try #require(try h.eventRecord().logoFile)
            let before = h.engine.snapshot
            let auditBefore = try h.auditRows().count
            h.engine.logoFiles.beforeCommit = { throw Boom() }

            await #expect(throws: Boom.self) { try await h.engine.setLogo(from: source) }

            #expect(try h.brandingFiles() == [String(old.dropFirst("branding/".count))])
            #expect(try h.eventRecord().logoFile == old)
            #expect(h.engine.snapshot == before)
            #expect(try h.auditRows().count == auditBefore)
        }
    }

    @Test(arguments: ["../outside.png", "/etc/hosts", "photos/1.jpg", "branding/../../x.png"])
    func aStoredLogoPathOutsideBrandingIsNeverPublished(path: String) async throws {
        try await withEngine { h in
            try h.setStoredLogoPath(path)
            try h.engine.reload()
            #expect(h.engine.snapshot.event.logoURL == nil)
        }
    }

    @Test func aLogoSymlinkEscapingBrandingIsNeverPublished() async throws {
        try await withEngine { h in
            let target = try h.writeFile("elsewhere.png", try PNGFixture.png())
            try FileManager.default.createSymbolicLink(
                at: h.store.brandingFolder.appendingPathComponent("link.png"),
                withDestinationURL: target)
            try h.setStoredLogoPath("branding/link.png")
            try h.engine.reload()
            #expect(h.engine.snapshot.event.logoURL == nil)
        }
    }
}

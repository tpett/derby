import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct BrandingCancellationTests {
    @Test func aCancelledSetLogoCommitsNothingAndLeavesNoFile() async throws {
        try await withEngine { h in
            let source = try h.writeFile("troop.png", try PNGFixture.png())
            let before = try h.auditRows().count
            let task = Task { try await h.engine.setLogo(from: source) }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(h.engine.snapshot.event.logoURL == nil)
            #expect(try h.eventRecord().logoFile == nil)
            #expect(try h.auditRows().count == before)
            #expect(try h.brandingFiles().isEmpty)
        }
    }

    @Test func aCancelledReplacementKeepsThePreviousLogo() async throws {
        try await withEngine { h in
            try await h.engine.setLogo(from: try h.writeFile("a.png", try PNGFixture.png()))
            let kept = try h.brandingFiles()
            let task = Task {
                try await h.engine.setLogo(from: try h.writeFile("b.png", try PNGFixture.png(width: 8)))
            }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try h.brandingFiles() == kept)
            #expect(h.engine.snapshot.event.logoURL != nil)
        }
    }
}

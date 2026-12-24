import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class ScoringChangeTextTests: XCTestCase {
    private func lines(_ edit: @escaping @Sendable (inout Settings) -> Void) async throws
        -> [String]
    {
        try await withSettingsFixture { f in
            try f.startRacing()
            guard case .needsConfirmation(let proposal) = try f.engine.updateSettings(edit) else {
                XCTFail("expected a proposal")
                return []
            }
            return SettingsMessages.lines(for: proposal)
        }
    }

    func testWeightShowsOuncesInHundredths() async throws {
        let lines = try await lines { $0.weightLimit = Weight(hundredths: 450) }
        XCTAssertEqual(lines, ["Weight limit: 5.00 oz → 4.50 oz"])
    }

    func testTogglesReadOnAndOff() async throws {
        let lines = try await lines { $0.dropSlowest = false }
        XCTAssertEqual(lines, ["Drop each car's slowest run: on → off"])
    }

    func testEveryScoringFieldHasALine() async throws {
        let lines = try await lines {
            $0.dropSlowest = false
            $0.weightLimit = Weight(hundredths: 450)
            $0.awardsPerLevel = 2
            $0.mergeBodyTypes = true
            $0.mergeLevels = true
            $0.openClassEnabled = false
        }
        XCTAssertEqual(
            lines,
            [
                "Drop each car's slowest run: on → off",
                "Weight limit: 5.00 oz → 4.50 oz",
                "Awards per level: 3 → 2",
                "Merge body types: off → on",
                "Merge levels: off → on",
                "Allow an Open class: on → off",
            ])
    }
}

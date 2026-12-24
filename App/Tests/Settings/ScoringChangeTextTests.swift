import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class ScoringChangeTextTests: XCTestCase {
    private func proposal(_ edit: (inout Settings) -> Void) -> ScoringProposal {
        var after = Settings()
        edit(&after)
        return ScoringProposal(before: Settings(), after: after)
    }

    func testWeightShowsOuncesInHundredths() {
        let lines = SettingsMessages.lines(
            for: proposal { $0.weightLimit = Weight(hundredths: 450) })
        XCTAssertEqual(lines, ["Weight limit: 5.00 oz → 4.50 oz"])
    }

    func testTogglesReadOnAndOff() {
        let lines = SettingsMessages.lines(for: proposal { $0.dropSlowest = false })
        XCTAssertEqual(lines, ["Drop each car's slowest run: on → off"])
    }

    func testEveryScoringFieldHasALine() {
        let lines = SettingsMessages.lines(
            for: proposal {
                $0.dropSlowest = false
                $0.weightLimit = Weight(hundredths: 450)
                $0.awardsPerLevel = 2
                $0.mergeBodyTypes = true
                $0.mergeLevels = true
                $0.openClassEnabled = false
            })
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

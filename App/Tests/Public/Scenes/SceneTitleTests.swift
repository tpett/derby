import XCTest

@testable import DerbyApp

final class SceneTitleTests: XCTestCase {
    private func measure(_ text: String, _ size: Int) -> Int { text.count * size / 2 }

    func testTitleThatFitsStaysOnOneLineAtFullSize() {
        let fit = WelcomeTitle.fit("Derby", baseSize: 100, boxWidth: 1000, measure: measure)
        XCTAssertEqual(fit.lines, ["Derby"])
        XCTAssertEqual(fit.size, 100)
        XCTAssertFalse(fit.truncates)
    }

    func testLongTitleWrapsToTwoBalancedLines() {
        let fit = WelcomeTitle.fit("Worthy Derby", baseSize: 100, boxWidth: 400, measure: measure)
        XCTAssertEqual(fit.lines, ["Worthy", "Derby"])
        XCTAssertEqual(fit.size, 100)
    }

    func testNeverMoreThanTwoLines() {
        let fit = WelcomeTitle.fit("One Two Three Four Five Six", baseSize: 100, boxWidth: 300, measure: measure)
        XCTAssertLessThanOrEqual(fit.lines.count, 2)
        XCTAssertEqual(fit.lines.joined(separator: " "), "One Two Three Four Five Six")
    }

    func testShrinksToFitButNotBelowHalf() {
        let fit = WelcomeTitle.fit("Worthy Derby", baseSize: 100, boxWidth: 250, measure: measure)
        XCTAssertEqual(fit.size, 83)
        let tiny = WelcomeTitle.fit(
            "Supercalifragilistic Expialidocious", baseSize: 100, boxWidth: 100, measure: measure)
        XCTAssertEqual(tiny.size, 50)
        XCTAssertTrue(tiny.truncates)
    }

    func testSingleLongWordShrinksAndTruncates() {
        let fit = WelcomeTitle.fit("Supercalifragilisticexpialidocious", baseSize: 100, boxWidth: 100, measure: measure)
        XCTAssertEqual(fit.lines, ["Supercalifragilisticexpialidocious"])
        XCTAssertEqual(fit.size, 50)
        XCTAssertTrue(fit.truncates)
    }

    func testExtraWhitespaceIsCollapsed() {
        let fit = WelcomeTitle.fit("  Worthy   Derby ", baseSize: 100, boxWidth: 400, measure: measure)
        XCTAssertEqual(fit.lines, ["Worthy", "Derby"])
    }

    func testEmptyTitleHasNoLines() {
        XCTAssertEqual(WelcomeTitle.fit("   ", baseSize: 100, boxWidth: 400, measure: measure).lines, [])
    }
}

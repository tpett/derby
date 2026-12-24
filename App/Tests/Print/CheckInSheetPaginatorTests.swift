import DerbyCore
import XCTest

@testable import DerbyApp

final class CheckInSheetPaginatorTests: XCTestCase {
    private func pages(_ roster: [Entry], title: String = "Synthetic Derby") -> [CheckInSheetPage] {
        CheckInSheetPaginator.pages(
            title: title, roster: roster, levels: rosterLevels, weightLimit: rosterLimit)
    }

    private func roster(_ count: Int) -> [Entry] {
        (0..<count).map { rosterEntry(Int64($0 + 1), number: $0 + 1, racer: "Racer \($0 + 1)") }
    }

    func testPageCountIsTheCeilingOfRowsOverRowsPerPage() {
        let size = CheckInSheetPaginator.rowsPerPage
        let cases = [(1, 1), (size, 1), (size + 1, 2), (2 * size, 2), (2 * size + 1, 3)]
        for (count, expected) in cases {
            let result = pages(roster(count))
            XCTAssertEqual(result.count, expected, "\(count) rows")
            XCTAssertEqual(result.flatMap(\.rows).count, count)
            XCTAssertTrue(result.allSatisfy { $0.rows.count <= size })
            XCTAssertEqual(result.map(\.number), Array(1...expected))
            XCTAssertTrue(result.allSatisfy { $0.count == expected })
        }
    }

    func testAnEmptyRosterIsOneMessagePage() {
        let result = pages([])
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].rows.isEmpty)
        XCTAssertEqual(result[0].emptyMessage, "No racers registered yet.")
        XCTAssertNil(pages(roster(1))[0].emptyMessage)
    }

    func testWithdrawnAndRemovedCarsAreLeftOff() {
        let entries = [
            rosterEntry(1, number: 1, racer: "Kept"),
            rosterEntry(2, number: 2, racer: "Gone", withdrawn: true),
            rosterEntry(3, number: 3, racer: "Deleted", removed: true),
        ]
        XCTAssertEqual(pages(entries).flatMap(\.rows).map(\.racerName), ["Kept"])
        let none = pages(Array(entries.dropFirst()))
        XCTAssertEqual(none.count, 1)
        XCTAssertEqual(none[0].emptyMessage, "No racers registered yet.")
    }

    func testRowsAreByCarNumberWithUnnumberedLastWhateverTheInputOrder() {
        let entries = [
            rosterEntry(5, number: nil, racer: "Late B"),
            rosterEntry(2, number: 9, racer: "Nine"),
            rosterEntry(4, number: nil, racer: "Late A"),
            rosterEntry(1, number: 3, racer: "Three"),
        ]
        let expected = ["Three", "Nine", "Late A", "Late B"]
        XCTAssertEqual(pages(entries).flatMap(\.rows).map(\.racerName), expected)
        XCTAssertEqual(pages(entries.reversed()).flatMap(\.rows).map(\.racerName), expected)
    }

    func testAnUnnumberedCarHasABlankNumber() {
        let rows = pages([rosterEntry(1, number: nil), rosterEntry(2, number: 7)]).flatMap(\.rows)
        XCTAssertEqual(rows.map(\.number), ["7", ""])
    }

    func testRowsCarryTheLevelAndTheOpenClass() {
        let entries = [
            rosterEntry(1, number: 1, level: 2),
            rosterEntry(2, number: 2, level: nil, class: .open),
        ]
        XCTAssertEqual(pages(entries).flatMap(\.rows).map(\.level), ["Hawks", "Open"])
    }

    func testEveryPageCarriesTheTitleAsTyped() {
        let result = pages(roster(40), title: "Pack 12 Derby")
        XCTAssertEqual(result.count, 3)
        XCTAssertTrue(result.allSatisfy { $0.title == "Pack 12 Derby" })
    }
}

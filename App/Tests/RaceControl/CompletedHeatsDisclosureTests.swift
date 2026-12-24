import DerbyCore
import XCTest

@testable import DerbyApp

final class CompletedHeatsDisclosureTests: XCTestCase {
    private func row(status: HeatStatus = .done, counts: Bool = true) -> CompletedHeatRow {
        let cell = CompletedLaneCell(
            lane: 1, entry: nil, car: "#7", racer: "Ann", time: "3.012", outcome: .finished, timeUs: 3_012_000,
            place: 1, hasRun: true)
        return CompletedHeatRow(id: 1, title: "Heat 1 of 3", status: status, counts: counts, cells: [cell])
    }

    func testValueNamesTheStatusAndWhetherTheHeatIsCollapsed() {
        let value = row().disclosureValue(expanded: false)
        XCTAssertTrue(value.contains("done"), value)
        XCTAssertTrue(value.contains("Collapsed"), value)
        XCTAssertTrue(value.contains("Lane 1 #7"), value)
    }

    func testValueNamesTheStatusAndWhetherTheHeatIsExpanded() {
        let value = row(status: .voided).disclosureValue(expanded: true)
        XCTAssertTrue(value.contains("voided"), value)
        XCTAssertTrue(value.contains("Expanded"), value)
    }

    func testValueSaysWhenTheHeatDoesNotCount() {
        XCTAssertTrue(row(counts: false).disclosureValue(expanded: true).contains("Does not count"))
        XCTAssertFalse(row().disclosureValue(expanded: true).contains("Does not count"))
    }

    func testHintIsGoneWhileAnEditOrSwapKeepsTheHeatOpen() {
        XCTAssertNil(row().disclosureHint(expanded: true, busy: true))
        XCTAssertNotNil(row().disclosureHint(expanded: true, busy: false))
        XCTAssertNotNil(row().disclosureHint(expanded: false, busy: false))
    }
}

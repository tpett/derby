import XCTest

@testable import DerbyApp

final class ScheduleLayoutTests: XCTestCase {
    private let tableWidthAt1440 = (1440 - 248) - 2 * 40 - 380 - 24

    func testEachLaneColumnFitsACarNumberBesideTheFixedColumnsInA1440Window() {
        XCTAssertGreaterThanOrEqual(
            ScheduleColumns.laneWidth(tableWidth: tableWidthAt1440, laneCount: 4), 56)
    }

    func testMoreLanesNarrowEachLaneColumn() {
        XCTAssertLessThan(
            ScheduleColumns.laneWidth(tableWidth: tableWidthAt1440, laneCount: 6),
            ScheduleColumns.laneWidth(tableWidth: tableWidthAt1440, laneCount: 4))
    }
}

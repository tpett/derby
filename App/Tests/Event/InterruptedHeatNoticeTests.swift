import DerbyEngine
import XCTest

@testable import DerbyApp

final class InterruptedHeatNoticeTests: XCTestCase {
    func testNoticeNamesTheHeatAndSaysItWasRestaged() {
        let notice = InterruptedHeatNotice(
            recovery: InterruptedHeatRecovery(heatID: 4, hadPendingResult: false), heatName: "Heat 3")
        XCTAssertTrue(notice.title.contains("Heat 3"))
        XCTAssertTrue(notice.detail.contains("staged"))
    }

    func testNoticeWithTimesTellsTheOperatorTheResultWasKept() {
        let kept = InterruptedHeatNotice(
            recovery: InterruptedHeatRecovery(heatID: 4, hadPendingResult: true), heatName: "Heat 3")
        let none = InterruptedHeatNotice(
            recovery: InterruptedHeatRecovery(heatID: 4, hadPendingResult: false), heatName: "Heat 3")
        XCTAssertTrue(kept.detail.contains("times"))
        XCTAssertTrue(kept.detail.contains("kept"))
        XCTAssertFalse(none.detail.contains("kept"))
        XCTAssertTrue(none.detail.contains("no times"))
    }
}
